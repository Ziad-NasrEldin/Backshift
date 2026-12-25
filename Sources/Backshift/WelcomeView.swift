import AppKit
import SwiftUI

/// First run: see the problem, allow access, fix one for real.
struct WelcomeView: View {
    static let size = CGSize(width: 560, height: 590)
    enum Step: Int { case hello, access, practice, done }

    @ObservedObject private var engine = Engine.shared
    @ObservedObject private var preferences = Preferences.shared
    @State private var step: Step
    @State private var practice = ""
    @State private var fixed = false
    @FocusState private var typing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var close: () -> Void

    init(step: Step = .hello, close: @escaping () -> Void) {
        _step = State(initialValue: step)
        self.close = close
    }

    private var title: (was: String, now: String) { (Sample.slip("welcome", for: engine.activeLayouts).was, "Welcome") }
    private var phrase: (was: String, now: String) { Sample.slip("hello there", for: engine.activeLayouts) }
    private var isBlue: Bool { step == .done || (step == .hello && fixed) || (step == .practice && fixed) }

    var body: some View {
        VStack(spacing: 0) {
            banner
            VStack(alignment: .leading, spacing: 18) { content }
                .padding(28)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Color(nsColor: .windowBackgroundColor))
        .ignoresSafeArea()
        .tint(Ink.blueFill)
        .onChange(of: engine.isTrusted) { _, trusted in
            if trusted, step == .access { go(.practice) }
        }
        .onChange(of: practice) { _, text in
            if step == .practice, text.trimmingCharacters(in: .whitespaces).lowercased() == phrase.now {
                withAnimation(.easeOut(duration: 0.45)) { fixed = true }
            }
        }
        .task(id: step) {
            guard step == .hello, !fixed else { return }
            try? await Task.sleep(for: .seconds(1.6))
            withAnimation(.easeOut(duration: 0.45)) { fixed = true }
        }
    }

    private var banner: some View {
        ZStack(alignment: .bottomLeading) {
            Ink.redFill
            // Blue floods in from the corner where the headline sits.
            Circle().fill(Ink.blueFill)
                .frame(width: 1300, height: 1300)
                .scaleEffect(isBlue ? 1 : 0.001)
                .position(x: 60, y: 230)
            arrows
            Text(headline)
                .font(.display(46)).foregroundStyle(.white)
                .contentTransition(.opacity)
                .lineLimit(2).minimumScaleFactor(0.6)
                .padding(28)
        }
        .frame(height: 270)
        .clipped()
        .animation(reduceMotion ? nil : .easeOut(duration: 0.45), value: isBlue)
    }

    private var arrows: some View {
        ZStack {
            ShiftArrow().fill(isBlue ? Ink.redFill : Ink.blueFill).offset(x: -22, y: 40)
            ShiftArrow().fill(Ink.overlap).offset(x: 22, y: 0)
        }
        .frame(width: 180, height: 180)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .offset(x: -50, y: 26)
        .accessibilityHidden(true)
    }

    private var headline: String {
        switch step {
        case .hello: fixed ? title.now : title.was
        case .access: "One switch"
        case .practice: fixed ? "Fixed" : "Your turn"
        case .done: "All set"
        }
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .hello:
            text("You typed it right. The layout was wrong.",
                 "Backshift turns the gibberish back into what you meant, in any app, and switches the layout for the next word.")
            HStack(spacing: 12) {
                TapKeys(size: 34)
                Text("Double-tap \(preferences.tapKey.name) right after a slip.").font(.system(size: 14))
            }
            Spacer()
            button("Continue") { go(engine.isTrusted ? .practice : .access) }
        case .access:
            text("Turn on Accessibility for Backshift",
                 "macOS asks for this before any app can see a key press or fix text in another app. Your words stay on this Mac, and password fields are always skipped.")
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Waiting for the switch in Privacy & Security…").font(.system(size: 13)).foregroundStyle(.secondary)
            }
            Spacer()
            button("Open System Settings") {
                Engine.askForAccess()
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
            }
        case .practice:
            text(fixed ? "That’s all there is to it." : "Fix this one",
                 fixed ? "Double-tap again any time to change text back. Backshift lives in the menu bar."
                       : "Click at the end of the text, then double-tap \(preferences.tapKey.name).")
            TextField("", text: $practice)
                .textFieldStyle(.plain)
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(fixed ? Ink.blue : Ink.red)
                .padding(.horizontal, 16).frame(height: 56)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(fixed ? Ink.blue : Ink.red, lineWidth: 2))
                .focused($typing)
                .accessibilityLabel("Practice text")
                .onAppear {
                    practice = phrase.was
                    typing = true
                    // Focusing selects everything. Put the caret at the end, where it is after typing.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        (NSApp.keyWindow?.firstResponder as? NSTextView)?.moveToEndOfDocument(nil)
                    }
                }
            if !fixed { TapKeys(size: 34) }
            Spacer()
            button(fixed ? "Start typing" : "Skip") {
                preferences.welcomed = true
                close()
            }
        case .done:
            EmptyView()
        }
    }

    private func go(_ next: Step) {
        fixed = false
        withAnimation(.easeOut(duration: 0.25)) { step = next }
    }

    private func text(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 20, weight: .bold))
            Text(detail).font(.system(size: 14)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func button(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).font(.system(size: 14, weight: .semibold)).frame(minWidth: 130).padding(.vertical, 4) }
            .buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
    }
}
