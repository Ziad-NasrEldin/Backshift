import AppKit
import BackshiftCore
import SwiftUI

struct MenuPanel: View {
    @ObservedObject private var engine = Engine.shared
    @ObservedObject private var preferences = Preferences.shared
    var open: (AppWindow) -> Void

    var body: some View {
        VStack(spacing: 12) {
            header
            if !engine.isTrusted { accessCard } else { fixCard }
            if engine.activeLayouts.count > 1 { layoutPicker }
            VStack(spacing: 0) {
                option("Smart switch", "Fix a slip when you press Space", "arrow.left.arrow.right", $preferences.smartSwitch)
                Divider().padding(.leading, 38)
                option("Spelling", "Fix clear typos as you go", "textformat.abc.dottedunderline", $preferences.spelling)
            }
            .disabled(!preferences.enabled)
            footer
        }
        .padding(14)
        .frame(width: 320)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Mark(size: 24)
            Text("Backshift").font(.system(size: 14, weight: .bold))
            Spacer()
            Toggle(isOn: $preferences.enabled) { EmptyView() }
                .accessibilityLabel("Backshift")
                .labelsHidden().toggleStyle(InkSwitch(width: 42))
                .help(preferences.enabled ? "Pause Backshift" : "Turn Backshift on")
        }
    }

    private var fixCard: some View {
        let summary = engine.lastSummary
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(summary?.was ?? sample.was).strikethrough().lineLimit(1).truncationMode(.head)
                Spacer(minLength: 0)
            }
            .font(.system(size: 15, weight: .medium))
            .padding(.horizontal, 14).frame(height: 38)
            .background(Ink.redFill)

            VStack(alignment: .leading, spacing: 10) {
                Text(summary?.now ?? sample.now)
                    .font(.display(26)).lineLimit(1).minimumScaleFactor(0.5)
                    .frame(height: 32, alignment: .leading)
                HStack(spacing: 8) {
                    TapKeys(size: 22, onInk: true)
                    Text(summary == nil ? "Double-tap right after a slip" : "Double-tap again to change it back")
                        .font(.system(size: 12))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Ink.blueFill)
        }
        .foregroundStyle(.white)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .saturation(preferences.enabled ? 1 : 0)
        .opacity(preferences.enabled ? 1 : 0.55)
        .animation(.easeOut(duration: 0.2), value: preferences.enabled)
        .accessibilityElement(children: .combine)
    }

    private var sample: (was: String, now: String) { Sample.greeting(for: engine.activeLayouts) }

    private var accessCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Backshift needs Accessibility access", systemImage: "hand.raised.fill")
                .font(.system(size: 13, weight: .semibold))
            Text("macOS asks for this before any app can fix text in another one.")
                .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button("Set up…") { open(.welcome) }.buttonStyle(.borderedProminent).tint(Ink.blueFill)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var layoutPicker: some View {
        HStack(spacing: 6) {
            ForEach(engine.activeLayouts) { layout in
                let isCurrent = layout.id == engine.currentLayoutID
                Button { engine.switchTo(layout) } label: {
                    HStack(spacing: 6) {
                        Text(layout.badge).font(.system(size: 11, weight: .heavy))
                        if engine.activeLayouts.count < 4 { Text(layout.name).font(.system(size: 12)).lineLimit(1) }
                    }
                    .frame(maxWidth: .infinity).frame(height: 30)
                    .foregroundStyle(isCurrent ? Color(nsColor: .windowBackgroundColor) : .primary)
                    .background(
                        isCurrent ? AnyShapeStyle(.primary) : AnyShapeStyle(.quaternary.opacity(0.6)),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(layout.name)
                .accessibilityAddTraits(isCurrent ? .isSelected : [])
            }
        }
    }

    private func option(_ title: String, _ detail: String, _ icon: String, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.system(size: 14, weight: .medium)).frame(width: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 13, weight: .medium))
                    Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
            }
        }
        .toggleStyle(InkSwitch(width: 34))
        .padding(.vertical, 8)
    }

    private var footer: some View {
        HStack(spacing: 14) {
            Text(preferences.fixes == 0
                ? "No fixes yet"
                : "\(preferences.fixes) \(preferences.fixes == 1 ? "fix" : "fixes"), about \(preferences.timeSaved) back")
                .font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit()
            Spacer()
            Button { open(.settings) } label: { Image(systemName: "gearshape") }
                .help("Settings").keyboardShortcut(",").accessibilityLabel("Settings")
            Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }
                .help("Quit Backshift").keyboardShortcut("q").accessibilityLabel("Quit Backshift")
        }
        .buttonStyle(.plain)
        .font(.system(size: 14))
    }
}

/// Example slips built from the user's own layouts.
enum Sample {
    private static let converter = Converter(lexicon: SystemLexicon())

    static func greeting(for layouts: [KeyLayout]) -> (was: String, now: String) { slip("hello", for: layouts) }

    /// `text` as it comes out when typed with the user's other layout on.
    static func slip(_ text: String, for layouts: [KeyLayout]) -> (was: String, now: String) {
        let latin = layouts.first { $0.coverage(of: text) == 1 }
        if let latin, let other = layouts.first(where: { $0 != latin && $0.coverage(of: text) < 0.5 }) {
            return (converter.convert(text, from: latin, to: other), text)
        }
        // Two layouts for the same alphabet, or only one so far: show a pair that reads clearly.
        guard let abc = KeyLayout.installed("com.apple.keylayout.ABC"),
              let other = KeyLayout.installed("com.apple.keylayout.RussianWin") else { return ("руддщ", "hello") }
        return (converter.convert(text, from: abc, to: other), text)
    }
}
