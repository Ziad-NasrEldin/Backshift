import AppKit
import BackshiftCore

/// Edits text the way a person would: Delete, then type. That works in every app, keeps Undo
/// working, and doesn't touch the clipboard.
@MainActor
final class Typist {
    private let source = CGEventSource(stateID: .privateState)

    func replace(deleting count: Int, with text: String) async {
        for _ in 0..<count { await press(51) }
        // Return would send a chat message and Tab would leave the field, so those are pasted.
        if text.count > 240 || text.contains(where: { $0.isNewline || $0 == "\t" }) {
            await paste(text)
        } else {
            for character in text { await type(String(character)) }
        }
    }

    /// Characters Delete removes one press at a time. Marks above Arabic and Hebrew letters go
    /// separately from their letter; é goes at once.
    static func deletions(for text: String) -> Int {
        text.reduce(0) { total, character in
            let scalars = character.unicodeScalars
            let separate = scalars.first.map { (0x0590...0x0FFF).contains($0.value) } ?? false
            return total + (separate ? scalars.count : 1)
        }
    }

    /// Lets the tap know when everything posted so far has gone through.
    func postFence() {
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: 0xFF, keyDown: false) else { return }
        event.tag = .fence
        event.post(tap: .cgSessionEventTap)
    }

    private func press(_ key: CGKeyCode, flags: CGEventFlags = []) async {
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down) else { continue }
            event.flags = flags
            event.tag = .typed
            event.post(tap: .cgSessionEventTap)
        }
        try? await Task.sleep(for: .milliseconds(1))
    }

    private func type(_ text: String) async {
        let units = Array(text.utf16)
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down) else { continue }
            event.flags = []
            event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            event.tag = .typed
            event.post(tap: .cgSessionEventTap)
        }
        try? await Task.sleep(for: .milliseconds(1))
    }

    // MARK: Clipboard, for the few cases that need it

    /// Asks the app to copy its selection. The clipboard is put back before this returns.
    func copySelection() async -> String? {
        let board = NSPasteboard.general
        let saved = Self.snapshot(board)
        let before = board.changeCount
        await press(8, flags: .maskCommand)
        for _ in 0..<25 where board.changeCount == before { try? await Task.sleep(for: .milliseconds(10)) }
        guard board.changeCount != before else { return nil }
        let text = board.string(forType: .string)
        Self.restore(saved, to: board)
        // With nothing selected, code editors copy the whole line, and it always ends in a newline.
        guard let text, !text.isEmpty, !text.hasSuffix("\n") else { return nil }
        return text
    }

    private func paste(_ text: String) async {
        let board = NSPasteboard.general
        let saved = Self.snapshot(board)
        board.clearContents()
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        // Clipboard managers skip items marked this way.
        item.setString("", forType: .init("org.nspasteboard.TransientType"))
        board.writeObjects([item])
        let ours = board.changeCount
        await press(9, flags: .maskCommand)
        try? await Task.sleep(for: .milliseconds(250))
        if board.changeCount == ours { Self.restore(saved, to: board) }
    }

    private static func snapshot(_ board: NSPasteboard) -> [[(NSPasteboard.PasteboardType, Data)]] {
        (board.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
        }
    }

    private static func restore(_ saved: [[(NSPasteboard.PasteboardType, Data)]], to board: NSPasteboard) {
        board.clearContents()
        board.writeObjects(saved.map { types in
            let item = NSPasteboardItem()
            for (type, data) in types { item.setData(data, forType: type) }
            return item
        })
    }
}
