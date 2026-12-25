import Carbon
import AppKit
import BackshiftCore
import Foundation

// backshift-e2e --app /Applications/Backshift.app [--shots dir] [--only text] [--enable-layouts]
//
// Drives the installed app with real key events in TextEdit, Safari and Terminal. It takes over
// the keyboard while it runs, so it refuses to start on a locked screen.

setvbuf(stdout, nil, _IOLBF, 0)
var options: [String: String] = [:]
var arguments = Array(CommandLine.arguments.dropFirst())
while let name = arguments.first {
    arguments.removeFirst()
    options[name] = arguments.first.map { $0.hasPrefix("--") ? "" : arguments.removeFirst() } ?? ""
}

func stop(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(2)
}

let shots = URL(filePath: options["--shots"] ?? "dist/e2e")
try FileManager.default.createDirectory(at: shots, withIntermediateDirectories: true)
let driver = Driver(shots: shots)
let app = URL(filePath: options["--app"] ?? "/Applications/Backshift.app")

guard FileManager.default.fileExists(atPath: app.path) else { stop("No app at \(app.path)") }
guard !Driver.isLocked else { stop("Unlock the screen first: this test types on the real keyboard stream.") }
guard AXIsProcessTrusted() else { stop("Allow Accessibility for the terminal running this test.") }

let names = ["ABC", "Arabic", "RussianWin"].map { "com.apple.keylayout.\($0)" }
if options["--enable-layouts"] != nil {
    for name in names { if let source = KeyLayout.source(name, installed: true) { TISEnableInputSource(source) } }
    KeyLayout.select(names[0])
    // Only the three layouts under test, whatever the machine started with.
    for extra in KeyLayout.enabled() where !names.contains(extra.id) {
        if let source = KeyLayout.source(extra.id) { TISDisableInputSource(source) }
    }
    driver.wait(1)
}
let enabled = KeyLayout.enabled()
guard let abc = enabled.first(where: { $0.id == names[0] }), let arabic = enabled.first(where: { $0.id == names[1] })
else { stop("Turn on the ABC and Arabic layouts, or pass --enable-layouts. Found: \(enabled.map(\.id))") }
let russian = enabled.first { $0.id == names[2] }
/// Smart switch needs a dictionary on both sides, and not every Mac has downloaded the Arabic one.
let lexicon = SystemLexicon()
let known = lexicon.hasDictionary(for: "ar") ? arabic : russian ?? arabic
print("Smart switch is tested with \(known.name)")
let startingLayout = KeyLayout.currentID()

/// Restarts Backshift with the given settings. Launch arguments override saved ones for that run only.
func launch(_ settings: String...) throws {
    for running in NSRunningApplication.runningApplications(withBundleIdentifier: "io.github.ziadnasreldin.backshift") {
        running.terminate()
    }
    driver.wait(0.8)
    if options["--direct"] != nil {
        // Runs as a child of this process, so it shares the terminal's Accessibility access.
        let process = Process()
        process.executableURL = app.appending(path: "Contents/MacOS/Backshift")
        process.arguments = ["-welcomed", "YES"] + settings
        try process.run()
    } else {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/open")
        process.arguments = ["-g", app.path, "--args", "-welcomed", "YES"] + settings
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failure(description: "open failed for \(app.path)") }
    }
    driver.wait(2.5)
    guard !NSRunningApplication.runningApplications(withBundleIdentifier: "io.github.ziadnasreldin.backshift").isEmpty
    else { throw Failure(description: "Backshift isn't running") }
}

func slip(_ text: String, on layout: KeyLayout, meant: KeyLayout) -> String {
    meant.strokes(typing: text)!.map { layout.text(for: $0) ?? "" }.joined()
}

var passed = 0, failed: [String] = []
func test(_ name: String, _ body: () throws -> Void) {
    if let only = options["--only"], !name.localizedCaseInsensitiveContains(only) { return }
    let start = Date()
    do {
        try body()
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: "io.github.ziadnasreldin.backshift").isEmpty
        else { throw Failure(description: "Backshift crashed") }
        passed += 1
        print("  ✓ \(name) (\(String(format: "%.1f", Date().timeIntervalSince(start))) s)")
    } catch {
        failed.append(name)
        print("  ✗ \(name): \(error)")
        driver.shot("FAILED-\(failed.count)")
    }
}

let textEdit = "com.apple.TextEdit"
func freshNote() throws {
    try driver.bringForward(textEdit)
    try driver.clearField()
}

// MARK: TextEdit

print("TextEdit")
let note = FileManager.default.temporaryDirectory.appending(path: "Backshift test.txt")
try "".write(to: note, atomically: true, encoding: .utf8)
driver.run("/usr/bin/open", "-a", "TextEdit", note.path)
try driver.bringForward(textEdit)
try driver.waitForFocus("AXTextArea")
let clipboard = "keep me \(UUID().uuidString)"
NSPasteboard.general.clearContents()
NSPasteboard.general.setString(clipboard, forType: .string)

do {
    try launch()

    test("double-tap fixes the last word and switches the layout") {
        try freshNote()
        try driver.use(arabic)
        try driver.type("hello", meant: abc)
        try driver.expect(slip("hello", on: arabic, meant: abc), "before")
        driver.shot("01-slip")
        driver.doubleShift(settle: 0.35)
        driver.shot("02-fixed")
        try driver.expect("hello", "after")
        try driver.expect(layout: abc)
    }
    test("the next word comes out right") {
        try driver.type(" world", meant: abc)
        try driver.expect("hello world", "after")
    }
    test("double-tapping again walks through layouts and back") {
        try freshNote()
        try driver.use(arabic)
        try driver.type("hello", meant: abc)
        driver.doubleShift()
        try driver.expect("hello", "first")
        for _ in 0..<(enabled.count - 1) { driver.doubleShift() }
        try driver.expect(slip("hello", on: arabic, meant: abc), "changed back")
        try driver.expect(layout: arabic)
    }
    test("one double-tap fixes a whole slipped sentence") {
        try freshNote()
        try driver.use(arabic)
        try driver.type("see you tomorrow morning", meant: abc)
        driver.shot("03-sentence-slip")
        driver.doubleShift(settle: 0.35)
        driver.shot("04-sentence-fixed")
        try driver.expect("see you tomorrow morning", "after")
    }
    test("good text before the slip is left alone") {
        try freshNote()
        try driver.use(abc)
        try driver.type("this is fine ", meant: abc)
        try driver.type("مرحبا", meant: arabic)
        driver.doubleShift()
        try driver.expect("this is fine مرحبا", "after")
        try driver.expect(layout: arabic)
    }
    test("capitals the wrong layout swallowed come back") {
        try freshNote()
        try driver.use(arabic)
        try driver.type("Good", meant: abc)
        try driver.expect("خخي", "before")
        driver.doubleShift()
        try driver.expect("Good", "after")
    }
    if let russian {
        test("with three layouts it picks the one that makes a word") {
            try freshNote()
            try driver.use(abc)
            try driver.type("привет", meant: russian)
            try driver.expect("ghbdtn", "before")
            driver.doubleShift()
            try driver.expect("привет", "after")
            try driver.expect(layout: russian)
        }
    }
    test("text typed earlier is fixed from the caret") {
        try freshNote()
        try driver.use(arabic)
        try driver.type("keyboard", meant: abc)
        try driver.key(123) // away and back to the end: Backshift forgets the key presses
        try driver.key(125, .maskCommand)
        driver.doubleShift()
        try driver.expect("keyboard", "after")
    }
    test("a selection is fixed exactly") {
        try freshNote()
        try driver.use(arabic)
        try driver.type("one two", meant: abc)
        try driver.key(123, [.maskShift, .maskAlternate])
        try driver.key(123, [.maskShift, .maskAlternate])
        try driver.key(0, .maskCommand)
        driver.shot("05-selection")
        driver.doubleShift()
        try driver.expect("one two", "after")
    }
    test("a selection of several lines is fixed") {
        try freshNote()
        try driver.use(arabic)
        try driver.type("first line", meant: abc)
        try driver.key(36)
        try driver.type("second line", meant: abc)
        try driver.key(0, .maskCommand)
        driver.doubleShift(settle: 1)
        try driver.expect("first line\nsecond line", "after")
    }
    test("keys typed during a fix land after it, in the new layout") {
        try freshNote()
        try driver.use(arabic)
        try driver.type("tomorrow", meant: abc)
        driver.doubleShift(settle: 0)
        try driver.type(" at noon", meant: abc, pause: 0.012)
        try driver.expect("tomorrow at noon", "after")
    }
    test("the clipboard is untouched") {
        let now = NSPasteboard.general.string(forType: .string)
        guard now == clipboard else { throw Failure(description: "found “\(now ?? "nothing")”") }
    }
    test("ordinary Shift use does nothing") {
        try freshNote()
        try driver.use(abc)
        try driver.type("Hi There", meant: abc)
        driver.modifier(56, .maskShift)
        driver.wait(0.6)
        driver.modifier(56, .maskShift)
        driver.modifier(56, .maskShift, hold: 0.4)
        driver.wait(0.5)
        try driver.expect("Hi There", "after")
        try driver.expect(layout: abc)
    }

    // MARK: Automatic fixes

    try launch("-smartSwitch", "YES", "-spelling", "YES")
    test("Smart switch fixes a slip on Space") {
        try freshNote()
        try driver.use(known)
        try driver.type("hello ", meant: abc)
        driver.shot("06-smart")
        try driver.expect("hello ", "after Space")
        try driver.expect(layout: abc)
        try driver.type("world ", meant: abc)
        try driver.expect("hello world ", "next word")
    }
    test("Smart switch keeps up with fast typing") {
        try freshNote()
        try driver.use(known)
        try driver.type("please call me tomorrow ", meant: abc, pause: 0.03)
        try driver.expect("please call me tomorrow ", "after")
    }
    test("a double-tap takes an automatic fix back, for good") {
        try freshNote()
        try driver.use(known)
        try driver.type("house ", meant: abc)
        try driver.expect("house ", "fixed")
        driver.doubleShift()
        let was = slip("house ", on: known, meant: abc)
        try driver.expect(was, "taken back")
        try driver.type("house ", meant: abc)
        driver.wait(0.4)
        try driver.expect(was + was, "left alone the second time")
    }
    test("Spelling fixes a clear typo and nothing else") {
        try freshNote()
        try driver.use(abc)
        try driver.type("becuase GitHub npm ", meant: abc)
        try driver.expect("because GitHub npm ", "after")
    }

    // MARK: Paused

    try launch("-enabled", "NO")
    test("paused means paused") {
        try freshNote()
        try driver.use(arabic)
        try driver.type("hello", meant: abc)
        driver.doubleShift()
        try driver.expect(slip("hello", on: arabic, meant: abc), "after")
    }

    // MARK: Safari

    print("Safari")
    try launch()
    let fields = [
        "text": "<textarea autofocus rows=3 autocomplete=off autocorrect=off spellcheck=false></textarea>",
        "password": "<input autofocus type=password oninput=\"document.title = 'typed ' + value\">",
    ]
    func openPage(_ field: String) throws {
        // A page of its own for each field: Safari doesn't reload one that is already open.
        let page = FileManager.default.temporaryDirectory.appending(path: "backshift-\(field).html")
        try """
        <!doctype html><meta charset="utf-8"><title>Backshift test</title>
        <style>body{font:28px system-ui;padding:60px}textarea,input{font:inherit;width:90%;padding:16px}</style>
        \(fields[field]!)
        <script>document.querySelector("[autofocus]").focus()</script>
        """.write(to: page, atomically: true, encoding: .utf8)
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/open")
        process.arguments = ["-a", "Safari", page.absoluteString]
        try process.run()
        process.waitUntilExit()
        try driver.bringForward("com.apple.Safari")
        driver.wait(3)
    }
    test("double-tap works in a web page") {
        try openPage("text")
        try driver.waitForFocus("AXTextArea")
        try driver.use(arabic)
        try driver.type("hello from safari", meant: abc)
        driver.doubleShift(settle: 0.4)
        driver.shot("07-safari")
        try driver.expect("hello from safari", "after")
    }

    try launch("-smartSwitch", "YES")
    test("Smart switch works in a web page") {
        try openPage("text")
        try driver.waitForFocus("AXTextArea")
        try driver.clearField()
        try driver.use(known)
        try driver.type("hello from safari ", meant: abc)
        try driver.expect("hello from safari ", "after")
    }
    test("password fields are left alone") {
        try openPage("password")
        try driver.waitForFocus("AXTextField")
        try driver.type("secret", meant: abc)
        driver.wait(0.5)
        let before = driver.windowTitle
        guard before?.contains("typed ") == true else { throw Failure(description: "nothing typed, title is “\(before ?? "none")”") }
        driver.doubleShift()
        driver.shot("09-password")
        let after = driver.windowTitle
        guard after == before else { throw Failure(description: "changed from “\(before ?? "")” to “\(after ?? "")”") }
    }

    // MARK: Terminal

    print("Terminal")
    test("double-tap works in Terminal, and Smart switch stays out") {
        let out = FileManager.default.temporaryDirectory.appending(path: "backshift-terminal.txt")
        try? FileManager.default.removeItem(at: out)
        let script = FileManager.default.temporaryDirectory.appending(path: "backshift-test.command")
        try "#!/bin/sh\nclear\ncat > '\(out.path)'\n".write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        driver.run("/usr/bin/open", "-a", "Terminal", script.path)
        try driver.bringForward("com.apple.Terminal")
        driver.wait(3)
        try driver.use(arabic)
        try driver.type("hello ", meant: abc)
        driver.wait(0.4)
        try driver.expect(layout: arabic)
        driver.doubleShift()
        driver.shot("08-terminal")
        try driver.key(36)
        driver.wait(0.3)
        try driver.key(2, .maskControl)
        driver.wait(0.5)
        let text = try String(contentsOf: out, encoding: .utf8)
        guard text == "hello \n" else { throw Failure(description: "found “\(text)”") }
    }
} catch {
    failed.append("setup")
    print("  ✗ \(error)")
    driver.shot("FAILED-setup")
}

if let startingLayout { KeyLayout.select(startingLayout) }
print("\n\(passed) passed, \(failed.count) failed")
exit(failed.isEmpty ? 0 : 1)
