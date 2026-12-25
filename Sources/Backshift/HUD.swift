import AppKit
import SwiftUI

/// A small label beside the caret: the slip, struck out, then what it became.
@MainActor
final class HUD {
    private let panel: NSPanel
    private var hide: DispatchWorkItem?

    init() {
        panel = NSPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.hidesOnDeactivate = false
    }

    func show(_ summary: Engine.Summary, near caret: CGRect?) {
        present(FixLabel(summary: summary), near: caret, for: 1.4)
    }

    func showNothing(near caret: CGRect?) { present(NothingLabel(), near: caret, for: 1.2) }

    private func present(_ view: some View, near caret: CGRect?, for seconds: Double) {
        let host = NSHostingView(rootView: AnyView(view.padding(14).fixedSize()))
        panel.contentView = host
        let size = host.fittingSize
        panel.setFrame(CGRect(origin: origin(for: size, near: caret), size: size), display: true)
        panel.alphaValue = 1
        panel.orderFrontRegardless()

        hide?.cancel()
        let work = DispatchWorkItem { [panel] in
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                panel.animator().alphaValue = 0
            } completionHandler: { if panel.alphaValue == 0 { panel.orderOut(nil) } }
        }
        hide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func origin(for size: CGSize, near caret: CGRect?) -> CGPoint {
        // Accessibility measures from the top of the main screen, AppKit from the bottom.
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        if let caret {
            let spot = CGPoint(x: caret.midX, y: top - caret.midY)
            if let screen = NSScreen.screens.first(where: { $0.frame.contains(spot) })?.visibleFrame {
                let above = top - caret.minY - 6
                let y = above + size.height < screen.maxY ? above : top - caret.maxY - size.height + 6
                return CGPoint(x: min(max(spot.x - size.width / 2, screen.minX), screen.maxX - size.width), y: y)
            }
        }
        let screen = NSScreen.main?.visibleFrame ?? .zero
        return CGPoint(x: screen.midX - size.width / 2, y: screen.minY + 80)
    }
}

private struct FixLabel: View {
    let summary: Engine.Summary
    @State private var landed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func short(_ text: String) -> String {
        let line = text.replacingOccurrences(of: "\n", with: " ")
        return line.count > 26 ? "…" + line.suffix(25) : line
    }

    var body: some View {
        HStack(spacing: 0) {
            Text(short(summary.was))
                .strikethrough()
                .padding(.horizontal, 11)
                .frame(maxHeight: .infinity)
                .background(summary.undone ? Ink.blueFill : Ink.redFill)
            HStack(spacing: 8) {
                Text(short(summary.now))
                if !summary.badge.isEmpty {
                    Text(summary.badge)
                        .font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background(.white.opacity(0.22), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                }
            }
            .padding(.horizontal, 11)
            .frame(maxHeight: .infinity)
            .background(summary.undone ? Ink.redFill : Ink.blueFill)
        }
        .font(.system(size: 14, weight: .semibold))
        .foregroundStyle(.white)
        .frame(height: 32)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .shadow(color: .black.opacity(0.28), radius: 7, y: 3)
        .scaleEffect(landed || reduceMotion ? 1 : 0.86, anchor: .bottom)
        .offset(y: landed || reduceMotion ? 0 : 6)
        .onAppear { withAnimation(.spring(duration: 0.26, bounce: 0.28)) { landed = true } }
    }
}

private struct NothingLabel: View {
    var body: some View {
        Text("No text to fix here")
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 12).frame(height: 30)
            .background(Color(hex: 0x23232B), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .shadow(color: .black.opacity(0.28), radius: 7, y: 3)
    }
}
