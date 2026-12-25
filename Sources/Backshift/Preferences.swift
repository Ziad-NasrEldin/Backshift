import AppKit
import BackshiftCore
import ServiceManagement

enum TapKey: String, CaseIterable, Identifiable {
    case shift, option, control
    var id: String { rawValue }
    var symbol: String { ["shift": "⇧", "option": "⌥", "control": "⌃"][rawValue]! }
    var name: String { rawValue.capitalized }
    var flag: CGEventFlags {
        switch self {
        case .shift: .maskShift
        case .option: .maskAlternate
        case .control: .maskControl
        }
    }
    var keyCodes: Set<Int64> {
        switch self {
        case .shift: [56, 60]
        case .option: [58, 61]
        case .control: [59, 62]
        }
    }
}

/// How much Backshift may do in an app.
enum AppRule: String, CaseIterable, Identifiable {
    case everything, manual, off
    var id: String { rawValue }
    var title: String {
        switch self {
        case .everything: "Everything"
        case .manual: "Double-tap only"
        case .off: "Off"
        }
    }
}

/// Settings and the fix counter. Everything is stored in this Mac's user defaults and nowhere else.
final class Preferences: ObservableObject {
    static let shared = Preferences()
    private let store = UserDefaults.standard

    @Published var enabled: Bool { didSet { store.set(enabled, forKey: "enabled") } }
    @Published var tapKey: TapKey { didSet { store.set(tapKey.rawValue, forKey: "tapKey") } }
    @Published var tapWindow: Double { didSet { store.set(tapWindow, forKey: "tapWindow") } }
    @Published var reach: Bool { didSet { store.set(reach, forKey: "reach") } }
    @Published var smartSwitch: Bool { didSet { store.set(smartSwitch, forKey: "smartSwitch") } }
    @Published var spelling: Bool { didSet { store.set(spelling, forKey: "spelling") } }
    @Published var showHUD: Bool { didSet { store.set(showHUD, forKey: "showHUD") } }
    @Published var welcomed: Bool { didSet { store.set(welcomed, forKey: "welcomed") } }
    @Published var skippedLayouts: Set<String> { didSet { store.set(Array(skippedLayouts), forKey: "skippedLayouts") } }
    @Published var rules: [String: AppRule] { didSet { store.set(rules.mapValues(\.rawValue), forKey: "rules") } }
    @Published private(set) var fixes: Int { didSet { store.set(fixes, forKey: "fixes") } }
    @Published private(set) var charactersFixed: Int { didSet { store.set(charactersFixed, forKey: "charactersFixed") } }

    /// Terminals and code editors are full of words no dictionary knows, so nothing automatic there.
    /// JetBrains IDEs already use double Shift for Search Everywhere.
    static let startingRules: [String: AppRule] = [
        "com.apple.Terminal": .manual, "com.googlecode.iterm2": .manual, "com.mitchellh.ghostty": .manual,
        "dev.warp.Warp-Stable": .manual, "com.apple.dt.Xcode": .manual, "com.microsoft.VSCode": .manual,
        "com.todesktop.230313mzl4w4u92": .manual, "dev.zed.Zed": .manual, "com.sublimetext.4": .manual,
        "com.jetbrains.intellij": .off, "com.jetbrains.pycharm": .off, "com.jetbrains.WebStorm": .off,
        "com.google.android.studio": .off,
    ]

    private init() {
        store.register(defaults: [
            "enabled": true, "tapKey": "shift", "tapWindow": 0.35, "reach": true,
            "smartSwitch": false, "spelling": false, "showHUD": true, "welcomed": false,
        ])
        enabled = store.bool(forKey: "enabled")
        tapKey = TapKey(rawValue: store.string(forKey: "tapKey") ?? "") ?? .shift
        tapWindow = store.double(forKey: "tapWindow")
        reach = store.bool(forKey: "reach")
        smartSwitch = store.bool(forKey: "smartSwitch")
        spelling = store.bool(forKey: "spelling")
        showHUD = store.bool(forKey: "showHUD")
        welcomed = store.bool(forKey: "welcomed")
        skippedLayouts = Set(store.stringArray(forKey: "skippedLayouts") ?? [])
        rules = (store.dictionary(forKey: "rules") as? [String: String])?
            .compactMapValues(AppRule.init(rawValue:)) ?? Self.startingRules
        fixes = store.integer(forKey: "fixes")
        charactersFixed = store.integer(forKey: "charactersFixed")
    }

    func rule(for bundleID: String?) -> AppRule {
        guard let bundleID else { return .everything }
        if let rule = rules[bundleID] { return rule }
        return bundleID.hasPrefix("com.jetbrains.") ? .off : .everything
    }

    func count(fixOf characters: Int) {
        fixes += 1
        charactersFixed += characters
    }

    /// Selecting, deleting and switching take about three seconds, then you type it all again at
    /// a typical five characters a second.
    var secondsSaved: Double { Double(fixes) * 3 + Double(charactersFixed) / 5 }

    var timeSaved: String {
        let seconds = Int(secondsSaved)
        if seconds < 60 { return "\(seconds) sec" }
        if seconds < 3600 { return "\(seconds / 60) min" }
        return String(format: "%.1f hr", Double(seconds) / 3600)
    }

    var opensAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            objectWillChange.send()
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                NSLog("Backshift: login item: \(error.localizedDescription)")
            }
        }
    }
}
