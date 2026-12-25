import AppKit
import SwiftUI

/// Two inks, after the red and blue pencil editors use. Red is the mistake, blue is the correction.
enum Ink {
    static let red = Color(nsColor: dynamic(light: 0xDE2C1A, dark: 0xFF6A55))
    static let blue = Color(nsColor: dynamic(light: 0x1F3DF5, dark: 0x8093FF))
    /// Fills behind white text. These stay the same in dark mode.
    static let redFill = Color(hex: 0xDE2C1A)
    static let blueFill = Color(hex: 0x1F3DF5)
    static let overlap = Color(hex: 0x170B52)

    private static func dynamic(light: UInt32, dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            NSColor(Color(hex: appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light))
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255)
    }
}

extension Font {
    static func display(_ size: CGFloat) -> Font { .system(size: size, weight: .heavy).width(.expanded) }
}

/// The Shift arrow, drawn on a 10 by 10 grid.
struct ShiftArrow: Shape {
    func path(in rect: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x / 10 * rect.width, y: rect.minY + y / 10 * rect.height)
        }
        return Path { path in
            path.addLines([p(5, 0), p(10, 5.4), p(7.3, 5.4), p(7.3, 10), p(2.7, 10), p(2.7, 5.4), p(0, 5.4)])
            path.closeSubpath()
        }
    }
}

/// The mark: two Shift arrows printed slightly out of register.
struct Mark: View {
    var size: CGFloat = 28
    /// 0 is out of register, 1 is a perfect overprint.
    var register: CGFloat = 0

    var body: some View {
        let arrow = size * 0.7, shift = size * 0.15 * (1 - register)
        ZStack {
            ShiftArrow().fill(Ink.redFill).frame(width: arrow, height: arrow).offset(x: -shift, y: shift)
            ShiftArrow().fill(Ink.blueFill).frame(width: arrow, height: arrow).offset(x: shift, y: -shift)
            ShiftArrow().fill(Ink.overlap).frame(width: arrow, height: arrow).offset(x: -shift, y: shift)
                .mask { ShiftArrow().frame(width: arrow, height: arrow).offset(x: shift, y: -shift) }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    /// Menu bar glyph: a solid arrow with the outline of the first one behind it.
    static func statusImage(enabled: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 18), flipped: true) { _ in
            func arrow(_ rect: CGRect) -> NSBezierPath { NSBezierPath(cgPath: ShiftArrow().path(in: rect).cgPath) }
            let back = arrow(CGRect(x: 1.5, y: 5, width: 11, height: 11))
            let front = arrow(CGRect(x: 7, y: 2, width: 11, height: 11))
            NSColor.black.setStroke()
            NSColor.black.setFill()
            back.lineWidth = 1.3
            back.lineJoinStyle = .round
            back.stroke()
            NSGraphicsContext.current?.compositingOperation = .clear
            front.lineWidth = 3
            front.stroke()
            front.fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            if enabled {
                front.fill()
            } else {
                front.lineWidth = 1.3
                front.lineJoinStyle = .round
                front.stroke()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = enabled ? "Backshift" : "Backshift, paused"
        return image
    }
}

/// A key that looks pressable.
struct Keycap: View {
    var label: String
    var size: CGFloat = 30
    var pressed = false
    var onInk = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
        Text(label)
            .font(.system(size: size * 0.48, weight: .semibold))
            .foregroundStyle(onInk ? Color.white : .primary)
            .frame(width: size, height: size)
            .background(shape.fill(onInk ? AnyShapeStyle(.white.opacity(0.2)) : AnyShapeStyle(Color(nsColor: .controlBackgroundColor))))
            .overlay(shape.strokeBorder(onInk ? Color.white.opacity(0.35) : .primary.opacity(0.16)))
            .offset(y: pressed ? size * 0.07 : 0)
            .background(shape.fill(onInk ? Color.black.opacity(0.28) : .primary.opacity(0.2)).offset(y: size * 0.08))
            .padding(.bottom, size * 0.08)
    }
}

struct TapKeys: View {
    @ObservedObject private var preferences = Preferences.shared
    var size: CGFloat = 30
    var onInk = false

    var body: some View {
        HStack(spacing: size * 0.18) {
            Keycap(label: preferences.tapKey.symbol, size: size, onInk: onInk)
            Keycap(label: preferences.tapKey.symbol, size: size, onInk: onInk)
        }
        .accessibilityElement()
        .accessibilityLabel("\(preferences.tapKey.name) twice")
    }
}

/// A switch that stays blue when it's on. The system one turns gray unless the app is frontmost,
/// which a menu bar app rarely is, and then on and off look alike.
struct InkSwitch: ToggleStyle {
    var width: CGFloat = 38
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let height = width * 0.58
        HStack(spacing: 10) {
            configuration.label
            Button { configuration.isOn.toggle() } label: {
                Capsule()
                    .fill(configuration.isOn ? AnyShapeStyle(Ink.blueFill) : AnyShapeStyle(.primary.opacity(0.2)))
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(.white).padding(2).shadow(color: .black.opacity(0.2), radius: 1, y: 1)
                    }
                    .frame(width: width, height: height)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: configuration.isOn)
        }
        .opacity(isEnabled ? 1 : 0.45)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}
