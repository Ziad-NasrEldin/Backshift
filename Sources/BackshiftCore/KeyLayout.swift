import Carbon
import Foundation

/// One physical key press: which key, and which modifiers change the character it makes.
public struct Stroke: Hashable, Sendable {
    public var keyCode: UInt16
    public var shift: Bool
    public var option: Bool
    public var caps: Bool

    public init(_ keyCode: UInt16, shift: Bool = false, option: Bool = false, caps: Bool = false) {
        self.keyCode = keyCode
        self.shift = shift
        self.option = option
        self.caps = caps
    }

    public static let space = Stroke(49)
}

/// A macOS keyboard layout, read from the system's own layout tables.
public final class KeyLayout: Identifiable, Hashable {
    public let id: String
    public let name: String
    public let languages: [String]

    /// Accents that wait for the next key. What they produce can't be known from the key alone.
    public let deadKeys: Set<Stroke>

    private let forward: [Stroke: String]
    private let reverse: [String: [Stroke]]
    private let longestToken: Int

    public init(id: String, name: String, languages: [String], forward: [Stroke: String], deadKeys: Set<Stroke> = []) {
        self.id = id
        self.deadKeys = deadKeys
        self.name = name
        self.languages = languages
        self.forward = forward

        // Text can only be traced back to keys on the plain and Shift layers, plus letters that
        // live on Option (ą on Polish Pro). Symbols on Option were typed on purpose.
        var reverse: [String: [Stroke]] = [:]
        for (stroke, text) in forward where !stroke.caps && !text.isEmpty {
            if stroke.option && !text.allSatisfy(\.isLetter) { continue }
            reverse[text, default: []].append(stroke)
        }
        for key in reverse.keys {
            reverse[key]?.sort { Self.cost($0) < Self.cost($1) }
            // A plain key always wins over an Option combination for the same character.
            if let first = reverse[key]?.first, !first.option { reverse[key]?.removeAll(where: \.option) }
        }
        self.reverse = reverse
        self.longestToken = reverse.keys.map(\.count).max() ?? 1
    }

    private static func cost(_ s: Stroke) -> Int {
        (s.option ? 1000 : 0) + (s.shift ? 200 : 0) + Int(s.keyCode)
    }

    public static func == (a: KeyLayout, b: KeyLayout) -> Bool { a.id == b.id }
    public func hash(into hasher: inout Hasher) { hasher.combine(id) }

    /// The language the layout is mainly for, as a BCP 47 code.
    public var language: String { languages.first ?? "en" }

    /// Two or three letters for tight spaces: EN, AR, RU.
    public var badge: String {
        String(language.split(whereSeparator: { $0 == "-" || $0 == "_" }).first ?? "??").uppercased()
    }

    public func text(for stroke: Stroke) -> String? { forward[stroke] }

    /// Every way the characters at `index` could have been typed, longest token first.
    /// Arabic has one key that types two letters (لا), so a token can be longer than a character.
    func tokens(in text: [Character], at index: Int) -> [(length: Int, stroke: Stroke)] {
        var found: [(Int, Stroke)] = []
        for length in stride(from: min(longestToken, text.count - index), through: 1, by: -1) {
            if let strokes = reverse[String(text[index..<index + length])], let best = strokes.first {
                found.append((length, best))
            }
        }
        return found
    }

    /// The key presses that type `text`, or nil if this layout can't type it.
    public func strokes(typing text: String) -> [Stroke]? {
        let chars = Array(text)
        var strokes: [Stroke] = [], index = 0
        while index < chars.count {
            if chars[index] == " " { strokes.append(.space); index += 1; continue }
            guard let token = tokens(in: chars, at: index).first else { return nil }
            strokes.append(token.stroke)
            index += token.length
        }
        return strokes
    }

    /// How many of the letters in `text` this layout can type.
    public func coverage(of text: String) -> Double {
        let letters = text.filter(\.isLetter)
        guard !letters.isEmpty else { return 0 }
        return Double(letters.filter { reverse[String($0)] != nil }.count) / Double(letters.count)
    }
}

// MARK: - Reading layouts from macOS

extension KeyLayout {
    /// Main block keys, including the extra ISO and JIS ones. The number pad is the same everywhere.
    static let keyCodes: [UInt16] = Array(0...50).filter { ![36, 48, 49].contains($0) } + [93, 94]

    public convenience init?(source: TISInputSource) {
        guard let id = Self.string(source, kTISPropertyInputSourceID),
              let name = Self.string(source, kTISPropertyLocalizedName),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }

        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        let languages = TISGetInputSourceProperty(source, kTISPropertyInputSourceLanguages)
            .map { Unmanaged<CFArray>.fromOpaque($0).takeUnretainedValue() as? [String] ?? [] } ?? []

        var forward: [Stroke: String] = [:]
        var dead: Set<Stroke> = []
        let keyboard = UInt32(LMGetKbdType())
        data.withUnsafeBytes { buffer in
            guard let layout = buffer.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return }
            for code in Self.keyCodes {
                for bits in 0..<8 {
                    let stroke = Stroke(code, shift: bits & 1 != 0, option: bits & 2 != 0, caps: bits & 4 != 0)
                    let made = Self.translate(stroke, layout, keyboard)
                    if let text = made.text { forward[stroke] = text }
                    if made.dead { dead.insert(stroke) }
                }
            }
        }
        forward[.space] = " "
        self.init(id: id, name: name, languages: languages, forward: forward, deadKeys: dead)
    }

    private static func translate(
        _ stroke: Stroke, _ layout: UnsafePointer<UCKeyboardLayout>, _ keyboard: UInt32
    ) -> (text: String?, dead: Bool) {
        var modifiers: UInt32 = 0
        if stroke.shift { modifiers |= UInt32(shiftKey >> 8) }
        if stroke.option { modifiers |= UInt32(optionKey >> 8) }
        if stroke.caps { modifiers |= UInt32(alphaLock >> 8) }

        func run(_ options: OptionBits) -> (String?, UInt32) {
            var state: UInt32 = 0
            var length = 0
            var chars = [UniChar](repeating: 0, count: 8)
            let status = UCKeyTranslate(
                layout, stroke.keyCode, UInt16(kUCKeyActionDown), modifiers, keyboard,
                options, &state, chars.count, &length, &chars)
            guard status == noErr, length > 0 else { return (nil, state) }
            let text = String(utf16CodeUnits: chars, count: length)
            // Control characters mean the key types nothing here.
            return (text.unicodeScalars.contains { $0.value < 32 || $0.value == 127 } ? nil : text, state)
        }
        return (run(OptionBits(kUCKeyTranslateNoDeadKeysMask)).0, run(0).1 != 0)
    }

    private static func string(_ source: TISInputSource, _ key: CFString) -> String? {
        TISGetInputSourceProperty(source, key).map {
            Unmanaged<CFString>.fromOpaque($0).takeUnretainedValue() as String
        }
    }

    static func sources(installed: Bool) -> [TISInputSource] {
        let filter = [kTISPropertyInputSourceType as String: kTISTypeKeyboardLayout as String] as CFDictionary
        return TISCreateInputSourceList(filter, installed)?.takeRetainedValue() as? [TISInputSource] ?? []
    }

    /// The layouts turned on in System Settings, in the user's order.
    public static func enabled() -> [KeyLayout] { sources(installed: false).compactMap(KeyLayout.init(source:)) }

    /// Any layout that ships with macOS, whether or not it is turned on.
    public static func installed(_ id: String) -> KeyLayout? {
        source(id, installed: true).flatMap(KeyLayout.init(source:))
    }

    public static func source(_ id: String, installed: Bool = false) -> TISInputSource? {
        sources(installed: installed).first { string($0, kTISPropertyInputSourceID) == id }
    }

    /// The active layout's ID, or nil while an input method such as Pinyin is active.
    public static func currentID() -> String? {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let type = string(source, kTISPropertyInputSourceType),
              type == kTISTypeKeyboardLayout as String
        else { return nil }
        return string(source, kTISPropertyInputSourceID)
    }

    @discardableResult
    public static func select(_ id: String) -> Bool {
        source(id).map { TISSelectInputSource($0) == noErr } ?? false
    }
}
