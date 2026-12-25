import Foundation

/// Recognises two quick, clean taps of a modifier key.
public struct DoubleTap {
    public var window: TimeInterval
    /// Holding the key longer than this is a normal Shift, not a tap.
    public var longestPress: TimeInterval = 0.28

    private var downAt: TimeInterval?
    private var firstTapAt: TimeInterval?

    public init(window: TimeInterval = 0.35) { self.window = window }

    public mutating func down(at time: TimeInterval) {
        if let first = firstTapAt, time - first > window { firstTapAt = nil }
        downAt = time
    }

    /// True when this release completes a double tap.
    public mutating func up(at time: TimeInterval) -> Bool {
        defer { downAt = nil }
        guard let down = downAt, time - down <= longestPress else {
            firstTapAt = nil
            return false
        }
        if let first = firstTapAt, down - first <= window {
            firstTapAt = nil
            return true
        }
        firstTapAt = time
        return false
    }

    /// Any other key or click means Shift was doing its normal job.
    public mutating func cancel() {
        downAt = nil
        firstTapAt = nil
    }
}

/// What was typed since the caret last jumped. Lives in memory only and is capped.
public struct TypingBuffer {
    public private(set) var typed: [Typed] = []
    private let limit = 400

    public init() {}

    public var isEmpty: Bool { typed.isEmpty }
    public var text: String { typed.map(\.text).joined() }

    public mutating func append(_ item: Typed) {
        typed.append(item)
        if typed.count > limit { typed.removeFirst(typed.count - limit) }
    }

    public mutating func backspace() {
        // Keys that typed nothing left nothing to delete.
        while typed.last?.text.isEmpty == true { typed.removeLast() }
        guard let last = typed.popLast() else { return }
        // One press of لا makes two characters, and Delete removes one of them. The leftover no
        // longer matches a key press, so the text before the caret must be read again.
        if last.text.count > 1 { typed = [] }
    }

    public mutating func clear() { typed = [] }

    public mutating func replace(with items: [Typed]) { typed = items }

    /// The words at the end that were typed in a single layout, plus the spaces after the last.
    public func trailingRun() -> (words: [[Typed]], gaps: [[Typed]], tail: [Typed], layoutID: String)? {
        var rest = typed[...]
        var tail: [Typed] = []
        while let last = rest.last, last.isSpace { tail.insert(last, at: 0); rest.removeLast() }
        guard let layoutID = rest.last?.layoutID else { return nil }

        var words: [[Typed]] = [], gaps: [[Typed]] = []
        var word: [Typed] = [], gap: [Typed] = []
        for item in rest.reversed() {
            if item.isSpace {
                if !word.isEmpty { words.insert(word, at: 0); word = [] }
                gap.insert(item, at: 0)
            } else {
                // A word typed across a layout switch is the edge of this run.
                guard item.layoutID == layoutID else { break }
                if !gap.isEmpty { gaps.insert(gap, at: 0); gap = [] }
                word.insert(item, at: 0)
            }
        }
        if !word.isEmpty { words.insert(word, at: 0) }
        // Gaps sit between words, so there is always one fewer.
        if gaps.count > words.count - 1 { gaps.removeFirst(gaps.count - words.count + 1) }
        return (words, gaps, tail, layoutID)
    }
}
