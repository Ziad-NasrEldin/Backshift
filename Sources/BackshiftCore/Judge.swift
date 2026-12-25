import Foundation

/// The decisions that need a dictionary: how far back a fix reaches, and when to act unasked.
public struct Judge {
    public let lexicon: Lexicon
    public let converter: Converter

    public init(lexicon: Lexicon) {
        self.lexicon = lexicon
        self.converter = Converter(lexicon: lexicon)
    }

    enum Verdict { case slip, fine, unsure }

    func verdict(_ was: String, _ now: String, from: KeyLayout, to: KeyLayout) -> Verdict {
        switch (lexicon.isWord(was, language: from.language), lexicon.isWord(now, language: to.language)) {
        case (false, true): return .slip
        case (true, false), (true, nil): return .fine
        default: return .unsure
        }
    }

    /// How many words, counted from the last, were typed in the wrong layout.
    /// The last one always counts, because the user asked. Earlier ones need evidence, and the
    /// walk stops at the first word that reads fine, so good text is never touched.
    public func reach(_ words: [(was: String, now: String)], from: KeyLayout, to: KeyLayout) -> Int {
        guard !words.isEmpty else { return 0 }
        var reach = 1, unsure = 0
        for (distance, word) in words.reversed().enumerated().dropFirst() {
            var verdict = verdict(word.was, word.now, from: from, to: to)
            // No dictionary for this layout, but the word is real in the other one. The user has
            // already said something is wrong, so that is evidence enough here.
            if verdict == .unsure, word.now.count >= 2,
               lexicon.isWord(word.was, language: from.language) == nil,
               lexicon.isWord(word.now, language: to.language) == true { verdict = .slip }
            switch verdict {
            case .slip:
                reach = distance + 1
                unsure = 0
            case .unsure:
                unsure += 1
                if unsure > 2 { return reach }
            case .fine:
                return reach
            }
        }
        return reach
    }

    /// Smart switch: is this finished word clearly a slip? Returns what it should have been.
    public func slip(_ typed: [Typed], from: KeyLayout, candidates: [KeyLayout]) -> (layout: KeyLayout, text: String)? {
        let was = typed.map(\.text).joined()
        guard typed.count >= 3, !Self.looksLikeCode(was),
              !Self.jargon.contains(was.trimmingEdges().lowercased()) else { return nil }
        for layout in candidates where layout != from {
            let now = converter.convert(typed, to: layout)
            guard now != was, now.trimmingEdges().count >= 3 else { continue }
            if verdict(was, now, from: from, to: layout) == .slip { return (layout, now) }
        }
        return nil
    }

    /// Spelling: a fix only when the word is plainly misspelled and the correction is close.
    public func spelling(_ word: String, language: String) -> String? {
        let core = word.trimmingEdges()
        guard core.count >= 4, core.allSatisfy(\.isLetter), core == core.lowercased(),
              lexicon.isWord(core, language: language) == false,
              let fix = lexicon.correction(for: core, language: language),
              fix != core, !fix.contains(where: \.isWhitespace),
              Self.distance(core, fix) <= (core.count > 6 ? 2 : 1),
              let range = word.range(of: core)
        else { return nil }
        return word.replacingCharacters(in: range, with: fix)
    }

    /// Typed on purpose all day, missing from the dictionary, and some are real words in another
    /// layout: npm on Arabic keys is رحو.
    static let jargon: Set<String> = [
        "apk", "arg", "args", "async", "auth", "aws", "bash", "cdn", "chmod", "cmd", "config", "const", "cron",
        "css", "csv", "curl", "dev", "div", "dmg", "dns", "docx", "env", "exe", "ffmpeg", "figma", "func", "gcc",
        "gif", "git", "gpt", "gpu", "grep", "href", "html", "http", "https", "img", "init", "ios", "ipad", "iphone",
        "jpeg", "jpg", "json", "jsx", "jwt", "kubectl", "llm", "localhost", "macos", "mkdir", "mp3", "mp4", "mysql",
        "nginx", "npm", "npx", "nvm", "oauth", "params", "pdf", "php", "pip", "png", "pnpm", "postgres", "pptx",
        "psql", "readme", "regex", "repo", "rgb", "rss", "sdk", "seo", "sms", "sql", "src", "ssd", "ssh", "ssl",
        "stderr", "stdin", "stdout", "struct", "sudo", "svg", "tmp", "tmux", "tsx", "ui", "uri", "url", "usb", "utf",
        "uuid", "ux", "vim", "vite", "vpn", "vps", "vscode", "wifi", "xcode", "xls", "xlsx", "xml", "yaml", "yml",
    ]

    /// Links, paths, handles and identifiers are typed on purpose.
    public static func looksLikeCode(_ text: String) -> Bool {
        if text.contains(where: { $0.isNumber || "@#_\\=<>{}()$%^*+|~`".contains($0) }) { return true }
        if text.contains("://") || text.hasPrefix("www.") || text.hasPrefix("/") || text.hasPrefix("-") { return true }
        // camelCase
        let letters = Array(text)
        return zip(letters, letters.dropFirst()).contains { $0.isLowercase && $1.isUppercase }
    }

    /// Edits between two words, counting a swap of neighbours ("teh") as one.
    static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        var d = [[Int]](repeating: [Int](repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in 0...a.count { d[i][0] = i }
        for j in 0...b.count { d[0][j] = j }
        guard !a.isEmpty, !b.isEmpty else { return max(a.count, b.count) }
        for i in 1...a.count {
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                d[i][j] = min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + cost)
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] {
                    d[i][j] = min(d[i][j], d[i - 2][j - 2] + 1)
                }
            }
        }
        return d[a.count][b.count]
    }
}
