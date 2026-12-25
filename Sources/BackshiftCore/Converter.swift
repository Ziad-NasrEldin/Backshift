import Foundation

/// A key press together with what it typed at the time.
public struct Typed: Equatable, Sendable {
    public var stroke: Stroke
    public var text: String
    public var layoutID: String

    public init(_ stroke: Stroke, _ text: String, layoutID: String) {
        self.stroke = stroke
        self.text = text
        self.layoutID = layoutID
    }

    public var isSpace: Bool { !text.isEmpty && text.allSatisfy(\.isWhitespace) }
}

/// Turns text typed in one layout into what the same keys type in another.
public struct Converter {
    public let lexicon: Lexicon

    public init(lexicon: Lexicon) { self.lexicon = lexicon }

    /// Exact: the keys are known, so there is nothing to guess.
    public func convert(_ typed: [Typed], to layout: KeyLayout) -> String {
        typed.map { layout.text(for: $0.stroke) ?? $0.text }.joined()
    }

    /// From text alone. Whitespace and characters the source layout can't type stay as they are.
    public func convert(_ text: String, from: KeyLayout, to: KeyLayout) -> String {
        var out = "", word: [Character] = []
        func flush() {
            guard !word.isEmpty else { return }
            out += convertWord(word, from: from, to: to)
            word = []
        }
        for c in text {
            if c.isWhitespace { flush(); out.append(c) } else { word.append(c) }
        }
        flush()
        return out
    }

    /// لا is one key (B) or two (G then H). Try the readings and prefer the one that is a word.
    private func convertWord(_ word: [Character], from: KeyLayout, to: KeyLayout) -> String {
        let limit = 32
        var partial: [(index: Int, text: String)] = [(0, "")]
        while let next = partial.firstIndex(where: { $0.index < word.count }) {
            let (index, text) = partial.remove(at: next)
            let tokens = from.tokens(in: word, at: index)
            if tokens.isEmpty {
                partial.insert((index + 1, text + String(word[index])), at: next)
                continue
            }
            let usable = partial.count < limit ? tokens : Array(tokens.prefix(1))
            for (offset, token) in usable.enumerated() {
                let made = to.text(for: token.stroke) ?? String(word[index..<index + token.length])
                partial.insert((index + token.length, text + made), at: next + offset)
            }
        }
        let readings = partial.map(\.text)
        guard readings.count > 1 else { return readings.first ?? String(word) }
        return readings.first { lexicon.isWord($0, language: to.language) == true } ?? readings[0]
    }

    /// Which layout a piece of text was most likely typed in.
    public func source(of text: String, among layouts: [KeyLayout], current: KeyLayout?) -> KeyLayout? {
        let scored = layouts.map { ($0, $0.coverage(of: text)) }
        guard let best = scored.map(\.1).max(), best > 0.5 else { return nil }
        let ties = scored.filter { $0.1 == best }.map(\.0)
        return ties.first { $0 == current } ?? ties.first
    }

    /// Where to convert to, best guess first. `recent` lists layout IDs, most recently used first.
    public func targets(
        for readings: [(layout: KeyLayout, text: String)], recent: [String]
    ) -> [(layout: KeyLayout, text: String)] {
        func rank(_ r: (layout: KeyLayout, text: String)) -> Int {
            let words = r.text.split(whereSeparator: \.isWhitespace)
            let real = words.contains { lexicon.isWord(String($0), language: r.layout.language) == true }
            return (real ? 0 : 1000) + (recent.firstIndex(of: r.layout.id) ?? 500)
        }
        return readings.enumerated()
            .sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }
            .map(\.element)
    }
}
