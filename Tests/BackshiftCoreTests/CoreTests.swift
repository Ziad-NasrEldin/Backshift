import XCTest
@testable import BackshiftCore

/// A dictionary with known contents. Which ones macOS has downloaded differs between Macs.
final class PocketLexicon: Lexicon {
    var words: [String: Set<String>] = [
        "en": ["hello", "world", "light", "right", "bright", "blob", "able", "see", "you", "tomorrow", "morning",
               "please", "say", "house"],
        "ar": ["مرحبا", "رحو"],
        "ru": ["привет"],
    ]
    private func base(_ language: String) -> String { String(language.prefix(2)) }
    func isWord(_ text: String, language: String) -> Bool? {
        words[base(language)].map { $0.contains(text.trimmingEdges().lowercased()) }
    }
    func correction(for word: String, language: String) -> String? { nil }
}

final class CoreTests: XCTestCase {
    static let lexicon = PocketLexicon()
    let converter = Converter(lexicon: CoreTests.lexicon)
    let judge = Judge(lexicon: CoreTests.lexicon)

    func layout(_ name: String) throws -> KeyLayout {
        try XCTUnwrap(KeyLayout.installed("com.apple.keylayout.\(name)"), "\(name) is not installed")
    }

    /// Finds the key presses that type `text` on `layout`.
    func press(_ text: String, on layout: KeyLayout) -> [Typed] {
        let chars = Array(text)
        var out: [Typed] = [], i = 0
        while i < chars.count {
            if chars[i] == " " { out.append(Typed(.space, " ", layoutID: layout.id)); i += 1; continue }
            let token = layout.tokens(in: chars, at: i).last!
            out.append(Typed(token.stroke, layout.text(for: token.stroke)!, layoutID: layout.id))
            i += token.length
        }
        return out
    }

    /// The keys for `text` on `intended`, but with `actual` active: a slip.
    func slip(_ text: String, meant intended: KeyLayout, on actual: KeyLayout) -> [Typed] {
        press(text, on: intended).map { Typed($0.stroke, actual.text(for: $0.stroke) ?? $0.text, layoutID: actual.id) }
    }

    // MARK: Conversion

    func testKnownSlipsInFiveScripts() throws {
        let abc = try layout("ABC")
        let cases: [(String, String, String)] = [
            ("Arabic", "اثممخ", "hello"),
            ("RussianWin", "руддщ", "hello"),
            ("Greek", "ηελλο", "hello"),
            ("Hebrew", "יקךךם", "hello"),
        ]
        for (name, wrong, right) in cases {
            let other = try layout(name)
            XCTAssertEqual(converter.convert(wrong, from: other, to: abc), right, name)
            XCTAssertEqual(converter.convert(right, from: abc, to: other), wrong, name)
        }
        XCTAssertEqual(converter.convert("ghbdtn", from: abc, to: try layout("RussianWin")), "привет")
        XCTAssertEqual(converter.convert("lvpfh", from: abc, to: try layout("ArabicPC")), "مرحبا")
        // Apple's own Arabic layout puts ر on N, not V.
        XCTAssertEqual(converter.convert("lnpfh", from: abc, to: try layout("Arabic")), "مرحبا")
    }

    func testRoundTripKeepsEveryLetter() throws {
        let abc = try layout("ABC")
        let text = "The quick brown fox jumps over the lazy dog"
        for name in ["RussianWin", "Ukrainian", "Hebrew"] {
            let other = try layout(name)
            let typed = slip(text, meant: abc, on: other)
            XCTAssertEqual(converter.convert(typed, to: abc), text, name)
        }
    }

    func testLamAlefIsReadAsOneKeyOrTwo() throws {
        let abc = try layout("ABC"), arabic = try layout("ArabicPC")
        for word in ["light", "right", "bright", "blob", "able"] {
            let wrong = slip(word, meant: abc, on: arabic).map(\.text).joined()
            XCTAssertTrue(wrong.contains("لا"), word)
            XCTAssertEqual(converter.convert(wrong, from: arabic, to: abc), word)
        }
    }

    func testConversionKeepsWhitespaceAndLines() throws {
        let abc = try layout("ABC"), arabic = try layout("Arabic")
        XCTAssertEqual(converter.convert("اثممخ\n\tصخقمي  ", from: arabic, to: abc), "hello\n\tworld  ")
    }

    func testCapsAndShiftSurvive() throws {
        let abc = try layout("ABC"), russian = try layout("RussianWin")
        XCTAssertEqual(converter.convert("Руддщ", from: russian, to: abc), "Hello")
        let caps = [Typed(Stroke(4, caps: true), "Р", layoutID: russian.id)]
        XCTAssertEqual(converter.convert(caps, to: abc), "H")
    }

    func testSourceLayoutIsRecognisedFromText() throws {
        let all = [try layout("ABC"), try layout("Arabic"), try layout("RussianWin")]
        XCTAssertEqual(converter.source(of: "اثممخ", among: all, current: all[0])?.id, all[1].id)
        XCTAssertEqual(converter.source(of: "руддщ", among: all, current: all[0])?.id, all[2].id)
        XCTAssertEqual(converter.source(of: "ghbdtn", among: all, current: all[1])?.id, all[0].id)
        XCTAssertNil(converter.source(of: "1234 !!", among: all, current: all[0]))
    }

    func testThreeLayoutsPickTheOneThatMakesAWord() throws {
        let abc = try layout("ABC"), arabic = try layout("Arabic"), russian = try layout("RussianWin")
        func best(_ text: String) -> String? {
            let readings = [arabic, russian].map { ($0, converter.convert(text, from: abc, to: $0)) }
            return converter.targets(for: readings, recent: []).first?.layout.id
        }
        XCTAssertEqual(best("ghbdtn"), russian.id)
        XCTAssertEqual(best("lnpfh"), arabic.id)
    }

    /// Shift+G types nothing at all on Apple's Arabic layout. The key press is still known.
    func testLettersTheWrongLayoutSwallowedComeBack() throws {
        let abc = try layout("ABC"), arabic = try layout("Arabic")
        let typed = press("Good", on: abc).map {
            Typed($0.stroke, arabic.text(for: $0.stroke) ?? "", layoutID: arabic.id)
        }
        XCTAssertEqual(typed.map(\.text).joined(), "خخي")
        XCTAssertEqual(converter.convert(typed, to: abc), "Good")
    }

    // MARK: Reach

    func testReachTakesTheWholeSlipAndStopsAtGoodText() throws {
        let abc = try layout("ABC"), arabic = try layout("Arabic")
        let good = "مرحبا".split(separator: " ").map { (was: String($0), now: "lnpfh") }
        let bad = "see you tomorrow morning".split(separator: " ").map {
            (was: slip(String($0), meant: abc, on: arabic).map(\.text).joined(), now: String($0))
        }
        XCTAssertEqual(judge.reach(good + bad, from: arabic, to: abc), 4)
        XCTAssertEqual(judge.reach(bad, from: arabic, to: abc), 4)
        XCTAssertEqual(judge.reach([], from: arabic, to: abc), 0)
    }

    func testReachIsOneWordWhenTheRestIsFine() throws {
        let abc = try layout("ABC"), arabic = try layout("Arabic")
        let words = [("please", "حمثشسث"), ("say", "سشغ"), ("lnpfh", "مرحبا")].map { (was: $0.0, now: $0.1) }
        XCTAssertEqual(judge.reach(words, from: abc, to: arabic), 1)
    }

    func testReachWorksWithoutADictionaryForTheWrongLayout() throws {
        let abc = try layout("ABC"), arabic = try layout("Arabic")
        let pocket = PocketLexicon()
        pocket.words["ar"] = nil
        let bad = ["see", "you", "tomorrow"].map { (was: slip($0, meant: abc, on: arabic).map(\.text).joined(), now: $0) }
        XCTAssertEqual(Judge(lexicon: pocket).reach(bad, from: arabic, to: abc), 3)
        // Acting unasked needs more certainty than that.
        XCTAssertNil(Judge(lexicon: pocket).slip(slip("hello", meant: abc, on: arabic), from: arabic, candidates: [abc]))
    }

    // MARK: Smart switch

    func testSmartSwitchFixesSlipsOnly() throws {
        let abc = try layout("ABC"), arabic = try layout("Arabic"), russian = try layout("RussianWin")
        XCTAssertEqual(judge.slip(slip("hello", meant: abc, on: arabic), from: arabic, candidates: [abc])?.text, "hello")
        XCTAssertEqual(judge.slip(slip("привет", meant: russian, on: abc), from: abc, candidates: [arabic, russian])?.text, "привет")
        for fine in ["hello", "github", "git", "ok", "swiftc", "https://x.co", "userName", "v2", "Ziad"] {
            XCTAssertNil(judge.slip(press(fine, on: abc), from: abc, candidates: [arabic, russian]), fine)
        }
    }

    // MARK: Spelling

    func testSystemDictionaryKnowsWordsFromNonsense() throws {
        let system = SystemLexicon()
        try XCTSkipUnless(system.hasDictionary(for: "en"), "No English dictionary on this Mac")
        XCTAssertEqual(system.isWord("hello,", language: "en"), true)
        XCTAssertEqual(system.isWord("ghbdtn", language: "en"), false)
        XCTAssertNil(system.isWord("salom", language: "uz"))
        // Any language macOS claims to have must refuse gibberish or be treated as missing.
        for code in ["ar", "ru", "he", "el"] { XCTAssertNotEqual(system.isWord(SystemLexicon.nonsense(for: code), language: code), true, code) }
    }

    func testSpellingFixesTyposAndLeavesTheRest() {
        let judge = Judge(lexicon: SystemLexicon())
        XCTAssertEqual(judge.spelling("becuase", language: "en"), "because")
        XCTAssertEqual(judge.spelling("recieve,", language: "en"), "receive,")
        for fine in ["because", "GitHub", "npm", "Xcode", "asdfghjkl", "v1.2.3"] {
            XCTAssertNil(judge.spelling(fine, language: "en"), fine)
        }
    }

    func testDistanceCountsASwapOnce() {
        XCTAssertEqual(Judge.distance("teh", "the"), 1)
        XCTAssertEqual(Judge.distance("kitten", "sitting"), 3)
        XCTAssertEqual(Judge.distance("", "abc"), 3)
    }

    // MARK: Double tap

    func testDoubleTap() {
        var tap = DoubleTap(window: 0.35)
        tap.down(at: 0); XCTAssertFalse(tap.up(at: 0.08))
        tap.down(at: 0.2); XCTAssertTrue(tap.up(at: 0.28))
        // A third tap starts over rather than firing again.
        tap.down(at: 0.4); XCTAssertFalse(tap.up(at: 0.45))
    }

    func testDoubleTapIgnoresSlowHeldAndInterruptedShift() {
        var tap = DoubleTap(window: 0.35)
        tap.down(at: 0); _ = tap.up(at: 0.05)
        tap.down(at: 0.9); XCTAssertFalse(tap.up(at: 0.95), "too slow")
        tap.cancel()
        tap.down(at: 2); XCTAssertFalse(tap.up(at: 2.6), "held")
        tap.down(at: 2.7); XCTAssertFalse(tap.up(at: 2.75), "first tap was a hold")
        tap.cancel()
        tap.down(at: 4); _ = tap.up(at: 4.05)
        tap.cancel() // a letter was typed
        tap.down(at: 4.2); XCTAssertFalse(tap.up(at: 4.25), "interrupted")
    }

    // MARK: Buffer

    func testBufferSplitsWordsAndTail() throws {
        let abc = try layout("ABC"), arabic = try layout("Arabic")
        var buffer = TypingBuffer()
        press("good ", on: abc).forEach { buffer.append($0) }
        slip("hello world ", meant: abc, on: arabic).forEach { buffer.append($0) }
        let run = try XCTUnwrap(buffer.trailingRun())
        XCTAssertEqual(run.words.map { $0.map(\.text).joined() }, ["اثممخ", "صخقمي"])
        XCTAssertEqual(run.gaps.count, 1)
        XCTAssertEqual(run.tail.count, 1)
        XCTAssertEqual(run.layoutID, arabic.id)
    }

    func testSmartSwitchLeavesTechWordsAlone() throws {
        let abc = try layout("ABC"), arabic = try layout("Arabic")
        let npm = slip("npm", meant: abc, on: abc)
        XCTAssertEqual(converter.convert(npm, to: arabic), "رحو") // a real word in Arabic
        XCTAssertNil(judge.slip(npm, from: abc, candidates: [abc, arabic]))
    }

    func testBackspaceOverLamAlefForgetsTheBuffer() throws {
        let abc = try layout("ABC"), arabic = try layout("ArabicPC")
        var buffer = TypingBuffer()
        slip("ab", meant: abc, on: arabic).forEach { buffer.append($0) }
        XCTAssertEqual(buffer.text, "شلا")
        buffer.backspace()
        XCTAssertTrue(buffer.isEmpty)
    }
}
