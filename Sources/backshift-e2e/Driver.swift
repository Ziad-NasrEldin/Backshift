import AppKit
import ApplicationServices
import BackshiftCore

struct Failure: Error, CustomStringConvertible { var description: String }

/// A pair of hands: presses real keys on the system's event stream and reads apps back.
final class Driver {
    let shots: URL
    private let source = CGEventSource(stateID: .hidSystemState)

    init(shots: URL) { self.shots = shots }

    static var isLocked: Bool {
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    // MARK: Keyboard

    func key(_ code: UInt16, _ flags: CGEventFlags = [], pause: Double = 0.025) throws {
        // Keys go wherever the focus is. Never type into a lock screen.
        guard !Self.isLocked else { throw Failure(description: "The screen is locked") }
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)!
            event.flags = flags
            event.post(tap: .cghidEventTap)
            wait(pause / 2)
        }
    }

    func modifier(_ code: UInt16, _ flag: CGEventFlags, hold: Double = 0.05) {
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)!
            event.type = .flagsChanged
            event.flags = down ? flag : []
            event.post(tap: .cghidEventTap)
            wait(hold)
        }
    }

    func doubleShift(settle: Double = 0.6) {
        modifier(56, .maskShift)
        modifier(56, .maskShift)
        wait(settle)
    }

    /// Presses the keys that type `text` on `meant`, whatever layout is active.
    func type(_ text: String, meant: KeyLayout, pause: Double = 0.025) throws {
        guard let strokes = meant.strokes(typing: text) else { throw Failure(description: "\(meant.name) can't type \(text)") }
        for stroke in strokes {
            try key(stroke.keyCode, stroke.shift ? .maskShift : [], pause: pause)
        }
    }

    func use(_ layout: KeyLayout) throws {
        for _ in 0..<10 {
            KeyLayout.select(layout.id)
            wait(0.12)
            if KeyLayout.currentID() == layout.id { wait(0.15); return }
        }
        throw Failure(description: "Could not switch to \(layout.name), still on \(KeyLayout.currentID() ?? "none")")
    }

    // MARK: Apps

    func wait(_ seconds: Double) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }

    @discardableResult
    func run(_ tool: String, _ arguments: String...) -> Int32 {
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        try? process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }

    func bringForward(_ bundleID: String) throws {
        for _ in 0..<60 {
            if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first {
                app.activate(options: [.activateAllWindows])
                wait(0.25)
                if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundleID { return }
            } else {
                wait(0.25)
            }
        }
        throw Failure(description: "\(bundleID) didn't come forward, \(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "nothing") is in front")
    }

    private func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    var focused: AXUIElement? {
        attribute(AXUIElementCreateSystemWide(), kAXFocusedUIElementAttribute).map { $0 as! AXUIElement }
    }

    var fieldText: String? { focused.flatMap { attribute($0, kAXValueAttribute) as? String } }

    var windowTitle: String? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        return attribute(AXUIElementCreateApplication(app.processIdentifier), kAXFocusedWindowAttribute)
            .flatMap { attribute($0 as! AXUIElement, kAXTitleAttribute) as? String }
    }

    func waitForFocus(_ role: String) throws {
        for _ in 0..<40 {
            if let focused, attribute(focused, kAXRoleAttribute) as? String == role { return }
            wait(0.25)
        }
        throw Failure(description: "No \(role) got the focus")
    }

    func expect(_ expected: String, _ what: String) throws {
        var last: String?
        for _ in 0..<30 {
            last = fieldText?.replacingOccurrences(of: "\u{00A0}", with: " ")
            if last == expected { return }
            wait(0.1)
        }
        throw Failure(description: "\(what): expected “\(expected)”, found “\(last ?? "nothing")”")
    }

    func expect(layout: KeyLayout) throws {
        for _ in 0..<15 {
            if KeyLayout.currentID() == layout.id { return }
            wait(0.1)
        }
        throw Failure(description: "expected layout \(layout.name), found \(KeyLayout.currentID() ?? "none")")
    }

    func clearField() throws {
        try key(0, .maskCommand)
        try key(51)
        wait(0.15)
    }

    func shot(_ name: String) {
        run("/usr/sbin/screencapture", "-x", shots.appending(path: "\(name).png").path)
    }
}
