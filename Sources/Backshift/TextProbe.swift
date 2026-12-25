import AppKit
import ApplicationServices
import Carbon

/// What can be learned about the text field in use, through macOS Accessibility.
struct TextProbe {
    var selection: String?
    /// Up to 400 characters before the caret, nil when the app doesn't say.
    var before: String?
    var caret: CGRect?
    var isSecure = false
    /// Browsers and Electron report their text late, so what they say can be out of date.
    var isWeb = false
    var found = false

    static func read() -> TextProbe {
        if IsSecureEventInputEnabled() { return TextProbe(isSecure: true) }
        if NSApp.isActive { return readOwnWindow() }

        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.25)
        guard let raw = copy(system, kAXFocusedUIElementAttribute) else { return TextProbe() }
        let element = raw as! AXUIElement
        AXUIElementSetMessagingTimeout(element, 0.25)

        var probe = TextProbe(found: true)
        if copy(element, kAXSubroleAttribute) as? String == kAXSecureTextFieldSubrole as String {
            probe.isSecure = true
            return probe
        }
        var names: CFArray?
        AXUIElementCopyAttributeNames(element, &names)
        let attributes = names as? [String] ?? []
        probe.isWeb = attributes.contains { $0.hasPrefix("AXDOM") || $0.hasPrefix("ChromeAX") }
        probe.selection = (copy(element, kAXSelectedTextAttribute) as? String).flatMap { $0.isEmpty ? nil : $0 }

        guard let rangeValue = copy(element, kAXSelectedTextRangeAttribute) else { return probe }
        var range = CFRange()
        guard AXValueGetValue(rangeValue as! AXValue, .cfRange, &range), range.location >= 0 else { return probe }

        let start = max(0, range.location - 400)
        var wanted = CFRange(location: start, length: range.location - start)
        if wanted.length == 0 {
            probe.before = ""
        } else if let value = AXValueCreate(.cfRange, &wanted),
                  let text = copy(element, kAXStringForRangeParameterizedAttribute, value) as? String {
            probe.before = text
        } else if let all = copy(element, kAXValueAttribute) as? String {
            let whole = all as NSString
            if range.location <= whole.length {
                probe.before = whole.substring(with: NSRange(location: start, length: range.location - start))
            }
        }

        var spot = CFRange(location: max(0, range.location - 1), length: max(1, range.length))
        if let value = AXValueCreate(.cfRange, &spot),
           let bounds = copy(element, kAXBoundsForRangeParameterizedAttribute, value) {
            var rect = CGRect.zero
            if AXValueGetValue(bounds as! AXValue, .cgRect, &rect), rect.height > 0, rect.height < 400 {
                probe.caret = rect
            }
        }
        return probe
    }

    /// Asking our own process through Accessibility would wait on ourselves.
    private static func readOwnWindow() -> TextProbe {
        guard let view = NSApp.keyWindow?.firstResponder as? NSTextView else { return TextProbe() }
        var probe = TextProbe(found: true)
        let range = view.selectedRange(), text = view.string as NSString
        if range.length > 0 { probe.selection = text.substring(with: range) }
        let start = max(0, range.location - 400)
        probe.before = text.substring(with: NSRange(location: start, length: range.location - start))
        var rect = view.firstRect(forCharacterRange: range, actualRange: nil)
        if let top = NSScreen.screens.first?.frame.maxY {
            rect.origin.y = top - rect.maxY
            probe.caret = rect
        }
        return probe
    }

    /// Electron apps only describe their text when an assistive app asks for it.
    static func wakeElectron(_ app: NSRunningApplication?) {
        guard let app else { return }
        AXUIElementSetAttributeValue(
            AXUIElementCreateApplication(app.processIdentifier), "AXManualAccessibility" as CFString, kCFBooleanTrue)
    }

    private static func copy(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    private static func copy(_ element: AXUIElement, _ name: String, _ argument: AXValue) -> CFTypeRef? {
        var value: CFTypeRef?
        let result = AXUIElementCopyParameterizedAttributeValue(element, name as CFString, argument, &value)
        return result == .success ? value : nil
    }
}
