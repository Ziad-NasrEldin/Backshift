import AppKit
import BackshiftCore
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    enum Page: String, CaseIterable, Identifiable {
        case general, layouts, automatic, apps, about
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
        var icon: String {
            switch self {
            case .general: "switch.2"
            case .layouts: "keyboard"
            case .automatic: "wand.and.rays"
            case .apps: "square.grid.2x2"
            case .about: "info.circle"
            }
        }
    }

    static let size = CGSize(width: 720, height: 500)
    @State var page: Page = .general
    var open: (AppWindow) -> Void

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            Group {
                switch page {
                case .general: GeneralPage(open: open)
                case .layouts: LayoutsPage()
                case .automatic: AutomaticPage()
                case .apps: AppsPage()
                case .about: AboutPage()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Color(nsColor: .windowBackgroundColor))
        .ignoresSafeArea()
        .tint(Ink.blueFill)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Mark(size: 26)
                Text("Backshift").font(.system(size: 14, weight: .bold))
            }
            .padding(.horizontal, 8).padding(.bottom, 14)
            ForEach(Page.allCases) { item in
                Button { page = item } label: {
                    Label { Text(item.title) } icon: { Image(systemName: item.icon).frame(width: 20) }
                        .font(.system(size: 13, weight: page == item ? .semibold : .regular))
                        .foregroundStyle(page == item ? Color.white : .primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 8).frame(height: 30)
                        .background(page == item ? Ink.blueFill : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(page == item ? .isSelected : [])
            }
            Spacer()
        }
        .padding(12).padding(.top, 34)
        .frame(width: 176)
        .background(.quaternary.opacity(0.35))
    }
}

private struct Note: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size: 12)).foregroundStyle(.secondary)
            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct GeneralPage: View {
    @ObservedObject private var preferences = Preferences.shared
    @ObservedObject private var engine = Engine.shared
    @State private var practice = ""
    var open: (AppWindow) -> Void

    var body: some View {
        Form {
            if !engine.isTrusted {
                Section {
                    LabeledContent {
                        Button("Set up…") { open(.welcome) }
                    } label: {
                        Label("Accessibility access is off", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(Ink.red)
                    }
                }
            }
            Section {
                Picker("Double-tap", selection: $preferences.tapKey) {
                    ForEach(TapKey.allCases) { Text("\($0.symbol)  \($0.name)").tag($0) }
                }
                LabeledContent("Tap speed") {
                    HStack {
                        Text("Quick").foregroundStyle(.secondary)
                        Slider(value: $preferences.tapWindow, in: 0.2...0.6).frame(width: 170).labelsHidden()
                            .accessibilityLabel("Tap speed")
                        Text("Relaxed").foregroundStyle(.secondary)
                    }
                    .font(.system(size: 12))
                }
                LabeledContent("Practice") {
                    TextField("", text: $practice, prompt: Text(Sample.greeting(for: engine.activeLayouts).was))
                        .textFieldStyle(.roundedBorder).frame(width: 240).labelsHidden()
                        .accessibilityLabel("Practice")
                }
            }
            Section {
                Toggle(isOn: $preferences.reach) {
                    Text("Fix the whole slip")
                    Note("Goes back through every word typed in the wrong layout and stops at the first one that reads fine. When off, only the last word is fixed.")
                }
                Toggle(isOn: $preferences.showHUD) {
                    Text("Show each fix beside the caret")
                }
            }
            Section {
                Toggle("Open at login", isOn: Binding(
                    get: { preferences.opensAtLogin }, set: { preferences.opensAtLogin = $0 }))
            }
        }
        .formStyle(.grouped)
    }
}

private struct LayoutsPage: View {
    @ObservedObject private var preferences = Preferences.shared
    @ObservedObject private var engine = Engine.shared

    var body: some View {
        Form {
            Section {
                ForEach(engine.layouts) { layout in
                    Toggle(isOn: Binding(
                        get: { !preferences.skippedLayouts.contains(layout.id) },
                        set: { on in
                            if on { preferences.skippedLayouts.remove(layout.id) } else { preferences.skippedLayouts.insert(layout.id) }
                        }
                    )) {
                        HStack(spacing: 10) {
                            Text(layout.badge).font(.system(size: 11, weight: .heavy))
                                .frame(width: 32, height: 22)
                                .background(.quaternary, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                            Text(layout.name)
                            if layout.id == engine.currentLayoutID { Text("In use").font(.system(size: 11)).foregroundStyle(.secondary) }
                        }
                    }
                }
            } footer: {
                Note(engine.activeLayouts.count < 2
                    ? "Backshift needs at least two layouts to convert between."
                    : engine.activeLayouts.count == 2
                    ? "Double-tapping again changes the text back."
                    : "Backshift picks the layout that makes a real word. Double-tap again to try the next one, and once more to change it back.")
            }
            Section {
                Button("Add a layout in System Settings…") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!)
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct AutomaticPage: View {
    @ObservedObject private var preferences = Preferences.shared

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $preferences.smartSwitch) {
                    Text("Smart switch")
                    Note("When you press Space, a word that means nothing in this layout but is a real word in another gets fixed, and the layout switches.")
                }
                Toggle(isOn: $preferences.spelling) {
                    Text("Spelling")
                    Note("Fixes a misspelled word when the right one is only a letter or two away. Uses the dictionaries on this Mac.")
                }
            } footer: {
                Note("Both leave names, links, code and numbers alone. Double-tap right after a fix to get your word back, and it won’t be changed again until you restart Backshift.")
            }
        }
        .formStyle(.grouped)
    }
}

private struct AppsPage: View {
    @ObservedObject private var preferences = Preferences.shared

    private struct Row: Identifiable {
        let id: String
        let name: String
        let icon: NSImage?
    }

    private var rows: [Row] {
        preferences.rules.keys.compactMap { id in
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
            return Row(id: id, name: FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""),
                       icon: NSWorkspace.shared.icon(forFile: url.path))
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        Form {
            Section {
                ForEach(rows) { row in
                    HStack(spacing: 10) {
                        if let icon = row.icon { Image(nsImage: icon).resizable().frame(width: 24, height: 24) }
                        Text(row.name)
                        Spacer()
                        Picker("Rule for \(row.name)", selection: Binding(
                            get: { preferences.rules[row.id] ?? .everything }, set: { preferences.rules[row.id] = $0 }
                        )) { ForEach(AppRule.allCases) { Text($0.title).tag($0) } }
                            .labelsHidden().fixedSize()
                    }
                }
                Button("Add an app…", action: add)
            } footer: {
                Note("Backshift does everything in apps that aren’t listed. Terminals and code editors start on double-tap only. JetBrains IDEs start off, because they use double Shift for search.")
            }
        }
        .formStyle(.grouped)
    }

    private func add() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(filePath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.prompt = "Add"
        guard panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier else { return }
        preferences.rules[id] = .manual
    }
}

private struct AboutPage: View {
    @ObservedObject private var preferences = Preferences.shared
    private let repo = URL(string: "https://github.com/Ziad-NasrEldin/Backshift")!
    private var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev" }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Backshift").font(.display(38))
                Text("Version \(version). Free and open source.").font(.system(size: 13)).opacity(0.9)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 190, alignment: .bottomLeading)
            .padding(24)
            .background(alignment: .topTrailing) {
                ZStack(alignment: .topTrailing) {
                    Ink.blueFill
                    ShiftArrow().fill(Ink.redFill).frame(width: 180, height: 180).offset(x: -70, y: 56)
                    ShiftArrow().fill(Ink.overlap).frame(width: 180, height: 180).offset(x: -24, y: 18)
                }
                .clipped()
            }
            Form {
                Section {
                    LabeledContent("Fixes so far", value: "\(preferences.fixes)")
                    LabeledContent("Time back, estimated", value: preferences.timeSaved)
                }
                Section {
                    Link("Source code on GitHub", destination: repo)
                    Link("Check for a new version", destination: repo.appending(path: "releases/latest"))
                } footer: {
                    Note("Backshift has no network code. What you type is never saved or sent anywhere.")
                }
            }
            .formStyle(.grouped)
        }
        .ignoresSafeArea()
    }
}
