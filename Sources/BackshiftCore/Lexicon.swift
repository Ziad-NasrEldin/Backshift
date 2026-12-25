import AppKit

/// Answers "is this a real word?" for a language.
public protocol Lexicon: AnyObject {
    /// nil when there is no dictionary for the language, so callers never treat "unknown" as "wrong".
    func isWord(_ text: String, language: String) -> Bool?
    func correction(for word: String, language: String) -> String?
}

/// The spelling dictionaries built into macOS. Lookups happen on this Mac.
public final class SystemLexicon: Lexicon {
    private let checker = NSSpellChecker.shared
    private let tag = NSSpellChecker.uniqueSpellDocumentTag()
    private var codes: [String: String?] = [:]

    public init() {}

    /// The first lookup in a language loads its dictionary. Do that before the user is waiting on it.
    public func warmUp(_ languages: [String]) {
        for language in languages { _ = isWord("a", language: language) }
    }

    func code(for language: String) -> String? {
        if let known = codes[language] { return known }
        let base = language.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? language
        let all = checker.availableLanguages
        let match = all.first { $0 == language.replacingOccurrences(of: "-", with: "_") }
            ?? all.first { $0 == base }
            ?? all.first { $0.hasPrefix(base + "_") }
        codes[language] = match
        return match
    }

    public func isWord(_ text: String, language: String) -> Bool? {
        guard let code = code(for: language) else { return nil }
        let word = text.trimmingEdges()
        guard !word.isEmpty, word.allSatisfy({ $0.isLetter || $0 == "'" || $0 == "’" || $0 == "-" }) else { return false }
        // The checker accepts any single letter. Only a few are words.
        if word.count == 1, code.hasPrefix("en") { return ["a", "i"].contains(word.lowercased()) }
        let miss = checker.checkSpelling(
            of: word, startingAt: 0, language: code, wrap: false,
            inSpellDocumentWithTag: tag, wordCount: nil)
        return miss.location == NSNotFound
    }

    public func correction(for word: String, language: String) -> String? {
        guard let code = code(for: language) else { return nil }
        return checker.correction(
            forWordRange: NSRange(location: 0, length: (word as NSString).length),
            in: word, language: code, inSpellDocumentWithTag: tag)
    }
}

extension String {
    /// Drops punctuation around a word: “hello,” becomes hello.
    public func trimmingEdges() -> String {
        var part = self[...]
        while let c = part.first, !c.isLetter && !c.isNumber { part.removeFirst() }
        while let c = part.last, !c.isLetter && !c.isNumber { part.removeLast() }
        return String(part)
    }
}
