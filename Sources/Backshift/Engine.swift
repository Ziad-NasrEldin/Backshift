import AppKit
import ApplicationServices
import BackshiftCore
import Carbon

/// Watches typing, and turns a double tap (or a finished word) into a fix.
/// Everything here, including the event tap's callback, runs on the main thread.
@MainActor
final class Engine: ObservableObject {
    static let shared = Engine()

    /// One version of the same text. Double-tapping again moves to the next one.
    struct Version {
        var layoutID: String?
        var text: String
        var typed: [Typed]?
    }

    struct Fix {
        enum Kind { case manual, smart, spelling }
        var kind: Kind
        var versions: [Version]
        var index: Int
        var current: Version { versions[index] }
    }

    /// Shown in the menu. Kept in memory until the next fix and never written down.
    struct Summary: Equatable {
        var was: String
        var now: String
        var badge: String
        var undone: Bool
    }

    @Published private(set) var isTrusted = AXIsProcessTrusted()
    @Published private(set) var isWatching = false
    @Published private(set) var layouts: [KeyLayout] = []
    @Published private(set) var currentLayoutID: String?
    @Published private(set) var lastSummary: Summary?

    private let preferences = Preferences.shared
    private let lexicon = SystemLexicon()
    private lazy var judge = Judge(lexicon: lexicon)
    private let tap = EventTap()
    private let typist = Typist()
    private lazy var hud = HUD()

    private var doubleTap = DoubleTap()
    private var buffer = TypingBuffer()
    private var lastFix: Fix?
    private var recent: [String] = []
    /// Words the user changed back. Left alone until Backshift restarts.
    private var ignored: Set<String> = []

    private var isFixing = false
    private var held: [CGEvent] = []
    private var fixNumber = 0

    // MARK: Lifecycle

    func start() {
        reloadLayouts()
        lexicon.warmUp(layouts.map(\.language))
        tap.handler = { [unowned self] type, event in MainActor.assumeIsolated { handle(type, event) } }

        let center = DistributedNotificationCenter.default()
        for name in [kTISNotifySelectedKeyboardInputSourceChanged, kTISNotifyEnabledKeyboardInputSourcesChanged] {
            center.addObserver(
                forName: .init(name! as String), object: nil, queue: .main
            ) { [weak self] _ in MainActor.assumeIsolated { self?.reloadLayouts() } }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.forget() } }

        checkTrust()
        // Also catches access being taken away: a tap left running without it would block typing.
        let timer = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkTrust() }
        }
        RunLoop.main.add(timer, forMode: .common)
    }

    func checkTrust() {
        let trusted = AXIsProcessTrusted()
        if trusted != isTrusted { isTrusted = trusted }
        if !trusted { tap.stop() } else if !tap.isRunning { tap.stop(); _ = tap.start() }
        if tap.isRunning != isWatching { isWatching = tap.isRunning }
    }

    static func askForAccess() {
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }

    private func reloadLayouts() {
        let enabled = KeyLayout.enabled()
        if enabled != layouts {
            layouts = enabled
            lexicon.warmUp(enabled.map(\.language))
        }
        noteCurrentLayout()
    }

    private func noteCurrentLayout() {
        let id = KeyLayout.currentID()
        if id != currentLayoutID { currentLayoutID = id }
        if let id, recent.first != id {
            recent.removeAll { $0 == id }
            recent.insert(id, at: 0)
        }
    }

    /// The layouts Backshift converts between.
    var activeLayouts: [KeyLayout] { layouts.filter { !preferences.skippedLayouts.contains($0.id) } }

    func switchTo(_ layout: KeyLayout) {
        KeyLayout.select(layout.id)
        noteCurrentLayout()
    }

    private func forget() {
        buffer.clear()
        lastFix = nil
        doubleTap.cancel()
    }

    // MARK: Events

    private func handle(_ type: CGEventType, _ event: CGEvent) -> CGEvent? {
        let tag = event.tag
        if tag == .typed { return event }
        if tag == .fence { reachedFence(); return nil }

        switch type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            forget()
        case .flagsChanged:
            modifierChanged(event)
        case .keyDown, .keyUp:
            // Keys pressed while a fix is being typed wait their turn, so nothing gets mixed up.
            if isFixing && tag != .replay {
                if let copy = event.copy() { held.append(copy) }
                return nil
            }
            if type == .keyDown { return keyDown(event, isReplay: tag == .replay) }
        default:
            break
        }
        return event
    }

    private func modifierChanged(_ event: CGEvent) {
        guard preferences.enabled, !isFixing else { return }
        let key = event.getIntegerValueField(.keyboardEventKeycode)
        let modifiers: CGEventFlags = [.maskShift, .maskAlternate, .maskControl, .maskCommand, .maskSecondaryFn]
        let down = event.flags.intersection(modifiers)
        guard preferences.tapKey.keyCodes.contains(key), down.subtracting(preferences.tapKey.flag).isEmpty else {
            doubleTap.cancel()
            return
        }
        doubleTap.window = preferences.tapWindow
        let time = ProcessInfo.processInfo.systemUptime
        if down.contains(preferences.tapKey.flag) {
            doubleTap.down(at: time)
        } else if doubleTap.up(at: time) {
            guard preferences.rule(for: frontApp) != .off else { return }
            begin { await self.fixByHand() }
        }
    }

    private var frontApp: String? { NSWorkspace.shared.frontmostApplication?.bundleIdentifier }

    private static let caretKeys: Set<Int64> = [36, 48, 53, 76, 115, 116, 117, 119, 121, 123, 124, 125, 126]

    private func keyDown(_ event: CGEvent, isReplay: Bool) -> CGEvent? {
        doubleTap.cancel()
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        let flags = event.flags

        if IsSecureEventInputEnabled() || flags.contains(.maskCommand) || flags.contains(.maskControl)
            || Self.caretKeys.contains(code) {
            forget()
            return event
        }
        if code == 51 {
            lastFix = nil
            if flags.contains(.maskAlternate) { buffer.clear() } else { buffer.backspace() }
            return event
        }

        noteCurrentLayout()
        guard let id = currentLayoutID, let layout = layouts.first(where: { $0.id == id }) else {
            forget() // an input method such as Pinyin is composing
            return event
        }
        let stroke = Stroke(
            UInt16(truncatingIfNeeded: code), shift: flags.contains(.maskShift),
            option: flags.contains(.maskAlternate), caps: flags.contains(.maskAlphaShift))
        if layout.deadKeys.contains(stroke) {
            forget()
            return event
        }
        if code == 49, !isReplay, fixFinishedWord(in: layout) { return nil }

        // Number pad keys aren't in the layout tables, so ask the event what it types.
        let text = code == 49 ? " " : layout.text(for: stroke) ?? (code >= 65 && code <= 92 ? Self.characters(event) : "")
        lastFix = nil
        buffer.append(Typed(stroke, text, layoutID: id))
        return event
    }

    private static func characters(_ event: CGEvent) -> String {
        var length = 0
        var units = [UniChar](repeating: 0, count: 4)
        event.keyboardGetUnicodeString(maxStringLength: 4, actualStringLength: &length, unicodeString: &units)
        return String(utf16CodeUnits: units, count: length)
    }

    // MARK: Doing a fix

    /// Holds the keyboard, runs the fix, then releases whatever was typed meanwhile, in order.
    private func begin(_ work: @escaping @MainActor () async -> Void) {
        guard !isFixing else { return }
        isFixing = true
        fixNumber += 1
        let number = fixNumber
        Task {
            await work()
            typist.postFence()
            // The fence always comes back. If it somehow doesn't, never leave the keyboard held.
            try? await Task.sleep(for: .seconds(1))
            if isFixing, fixNumber == number { release(); isFixing = false }
        }
    }

    private func reachedFence() {
        if held.isEmpty {
            isFixing = false
        } else {
            release()
            typist.postFence()
        }
    }

    private func release() {
        let events = held
        held = []
        for event in events {
            event.tag = .replay
            event.post(tap: .cgSessionEventTap)
        }
    }

    private func apply(_ fix: Fix, replacing count: Int, was: String, caret: CGRect?) async {
        var fix = fix
        let now = fix.current
        await typist.replace(deleting: count, with: now.text)
        if let id = now.layoutID, id != currentLayoutID {
            KeyLayout.select(id)
            noteCurrentLayout()
            // Apps hear about the new layout a moment later. Held keys must not beat it there.
            try? await Task.sleep(for: .milliseconds(held.isEmpty ? 10 : 60))
        }
        if let typed = now.typed { buffer.replace(with: typed) } else { buffer.clear() }

        let undone = fix.index == 0
        if undone, fix.kind != .manual {
            ignored.insert(now.text.trimmingEdges().lowercased())
            fix.kind = .manual
        }
        lastFix = fix
        if !undone { preferences.count(fixOf: now.text.count) }

        let badge = now.layoutID.flatMap { id in layouts.first { $0.id == id }?.badge } ?? ""
        let summary = Summary(
            was: was.trimmingCharacters(in: .whitespacesAndNewlines),
            now: now.text.trimmingCharacters(in: .whitespacesAndNewlines), badge: badge, undone: undone)
        lastSummary = summary
        if preferences.showHUD { hud.show(summary, near: caret) }
    }

    // MARK: Double tap

    private func fixByHand() async {
        var probe = TextProbe.read()
        guard !probe.isSecure else { return }

        if var fix = lastFix {
            let old = fix.current
            fix.index = (fix.index + 1) % fix.versions.count
            await apply(fix, replacing: Typist.deletions(for: old.text), was: old.text, caret: probe.caret)
            return
        }
        if !buffer.isEmpty {
            // Native apps answer truthfully but sometimes a beat late. Give them a moment to agree.
            for _ in 0..<4 where !agrees(probe) {
                try? await Task.sleep(for: .milliseconds(40))
                probe = TextProbe.read()
            }
            if agrees(probe), let (fix, count) = planFromKeys() {
                await apply(fix, replacing: count, was: fix.versions[0].text, caret: probe.caret)
                return
            }
        }
        if let selected = probe.selection {
            await fixSelection(selected, caret: probe.caret)
        } else if let before = probe.before {
            if let (fix, count) = planFromText(before) {
                await apply(fix, replacing: count, was: fix.versions[0].text, caret: probe.caret)
            } else {
                hud.showNothing(near: probe.caret)
            }
        } else {
            TextProbe.wakeElectron(NSWorkspace.shared.frontmostApplication)
            if let selected = await typist.copySelection() {
                await fixSelection(selected, caret: probe.caret)
            } else {
                hud.showNothing(near: nil)
            }
        }
    }

    /// Whether the text before the caret is what was typed. Autocorrect, for one, can change it.
    private func agrees(_ probe: TextProbe) -> Bool {
        guard let before = probe.before, !probe.isWeb, let run = buffer.trailingRun(), let word = run.words.last
        else { return true }
        return before.hasSuffix((word + run.tail).map(\.text).joined())
    }

    /// Exact path: the keys that made the text are known.
    private func planFromKeys() -> (Fix, Int)? {
        guard let run = buffer.trailingRun(),
              let from = layouts.first(where: { $0.id == run.layoutID }) else { return nil }
        // Already switched by hand? Then that's where the text should go.
        let current = currentLayoutID
        let options = activeLayouts.filter { $0 != from }
        guard !options.isEmpty, let last = run.words.last else { return nil }

        var ranked = judge.converter.targets(
            for: options.map { ($0, judge.converter.convert(last, to: $0)) }, recent: recent)
        if let current, current != from.id, let i = ranked.firstIndex(where: { $0.layout.id == current }) {
            ranked.insert(ranked.remove(at: i), at: 0)
        }
        let target = ranked[0].layout
        let reach = preferences.reach
            ? judge.reach(run.words.map { word in
                (word.map(\.text).joined(), judge.converter.convert(word, to: target))
            }, from: from, to: target)
            : 1

        var span: [Typed] = []
        for i in (run.words.count - reach)..<run.words.count {
            span += run.words[i]
            if i < run.words.count - 1 { span += run.gaps[i] }
        }
        span += run.tail

        let versions = [Version(layoutID: from.id, text: span.map(\.text).joined(), typed: span)]
            + ranked.map { option in
                let typed = span.map {
                    Typed($0.stroke, option.layout.text(for: $0.stroke) ?? $0.text, layoutID: option.layout.id)
                }
                return Version(layoutID: option.layout.id, text: typed.map(\.text).joined(), typed: typed)
            }
        guard let fix = Self.manualFix(versions) else { return nil }
        return (fix, Typist.deletions(for: versions[0].text))
    }

    /// Text path: work back from the characters before the caret.
    private func planFromText(_ before: String) -> (Fix, Int)? {
        let line = before.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).last.map(String.init) ?? ""
        let body = String(line.reversed().drop(while: \.isWhitespace).reversed())
        let tail = String(line.dropFirst(body.count))
        let words = body.split(whereSeparator: \.isWhitespace)
        guard let last = words.last, let from = source(of: String(last)),
              let ranked = readings(of: String(last), from: from) else { return nil }

        let target = ranked[0].layout
        let reach = preferences.reach
            ? judge.reach(words.map { (String($0), judge.converter.convert(String($0), from: from, to: target)) }, from: from, to: target)
            : 1
        let was = String(body[words[words.count - reach].startIndex...]) + tail
        return plan(was, from: from, ranked: ranked.map(\.layout)).map { ($0, Typist.deletions(for: was)) }
    }

    private func fixSelection(_ text: String, caret: CGRect?) async {
        guard let from = source(of: text), let ranked = readings(of: text, from: from),
              let fix = plan(text, from: from, ranked: ranked.map(\.layout))
        else { return hud.showNothing(near: caret) }
        // Typing over a selection replaces it.
        await apply(fix, replacing: 0, was: text, caret: caret)
    }

    private func source(of text: String) -> KeyLayout? {
        judge.converter.source(of: text, among: activeLayouts, current: layouts.first { $0.id == currentLayoutID })
    }

    private func readings(of text: String, from: KeyLayout) -> [(layout: KeyLayout, text: String)]? {
        let options = activeLayouts.filter { $0 != from }
            .map { ($0, judge.converter.convert(text, from: from, to: $0)) }
        return options.isEmpty ? nil : judge.converter.targets(for: options, recent: recent)
    }

    private func plan(_ text: String, from: KeyLayout, ranked: [KeyLayout]) -> Fix? {
        let versions = [Version(layoutID: from.id, text: text, typed: nil)] + ranked.map {
            Version(layoutID: $0.id, text: judge.converter.convert(text, from: from, to: $0), typed: nil)
        }
        return Self.manualFix(versions)
    }

    /// Drops versions that read the same, such as US and ABC, so every double tap shows a change.
    private static func manualFix(_ versions: [Version]) -> Fix? {
        var seen: Set<String> = []
        let distinct = versions.filter { seen.insert($0.text).inserted }
        return distinct.count > 1 ? Fix(kind: .manual, versions: distinct, index: 1) : nil
    }

    // MARK: Automatic fixes

    /// Called as Space goes down, before the app sees it. True when a fix takes the key over.
    private func fixFinishedWord(in layout: KeyLayout) -> Bool {
        guard preferences.enabled, preferences.smartSwitch || preferences.spelling,
              preferences.rule(for: frontApp) == .everything,
              let run = buffer.trailingRun(), run.tail.isEmpty, run.layoutID == layout.id, let word = run.words.last
        else { return false }
        let was = word.map(\.text).joined()
        guard !ignored.contains(was.trimmingEdges().lowercased()) else { return false }

        let space = Typed(.space, " ", layoutID: layout.id)
        let original = Version(layoutID: layout.id, text: was + " ", typed: word + [space])
        let fixed: Version
        let kind: Fix.Kind
        if let slip = judge.slip(word, from: layout, candidates: activeLayouts) {
            // Even with Smart switch off, a slip is not a typo. Leave it for a double tap.
            guard preferences.smartSwitch else { return false }
            let typed = word.map { Typed($0.stroke, slip.layout.text(for: $0.stroke) ?? $0.text, layoutID: slip.layout.id) }
            fixed = Version(layoutID: slip.layout.id, text: slip.text + " ", typed: typed + [Typed(.space, " ", layoutID: slip.layout.id)])
            kind = .smart
        } else if preferences.spelling, let right = judge.spelling(was, language: layout.language) {
            fixed = Version(layoutID: layout.id, text: right + " ", typed: nil)
            kind = .spelling
        } else {
            return false
        }

        begin {
            let probe = TextProbe.read()
            // A password field, or text that isn't what was typed: just let the Space through.
            guard !probe.isSecure, self.agrees(probe) else {
                await self.typist.replace(deleting: 0, with: " ")
                self.buffer.append(space)
                return
            }
            let fix = Fix(kind: kind, versions: [original, fixed], index: 1)
            await self.apply(fix, replacing: Typist.deletions(for: was), was: was, caret: probe.caret)
        }
        return true
    }
}
