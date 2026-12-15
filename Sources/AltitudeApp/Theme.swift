import AppKit
import SwiftUI

/// Night-instrument palette: ink-tinted neutrals and one sky-blue instrument light. Light and dark variants.
enum Palette {
    static let sidebar = dyn(0xeef1f5, 0x07080d)
    static let page = dyn(0xf5f7fa, 0x0b0d14)
    static let card = dyn(0xffffff, 0x11141c)
    static let raised = dyn(0xeceff4, 0x1a1e28)
    static let text = dyn(0x111827, 0xeef0f5)
    static let secondary = dyn(0x4b5565, 0xa3a9b8)
    static let muted = dyn(0x6b7487, 0x7a8296)
    static let hairline = dyn(0x111827, 0xeef0f5).opacity(0.08)
    static let accent = dyn(0x1f6fd1, 0x5aa9ff)          // darker on light surfaces for 4.5:1 text contrast
    static let positive = dyn(0x16a34a, 0x4cc38a)
    static let negative = dyn(0xdc2626, 0xe5484d)
    static let caution = dyn(0xb45309, 0xe0a44a)
    static let primaryFill = dyn(0x111827, 0xeef0f5)      // primary button: ink on light, off-white on dark
    static let onPrimary = dyn(0xffffff, 0x0b0d14)

    private static func dyn(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let v = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255, blue: CGFloat(v & 0xff) / 255, alpha: 1)
        })
    }
}

/// One easing curve everywhere; durations by purpose.
enum Motion {
    static func ease(_ duration: Double) -> Animation { .timingCurve(0.22, 1, 0.36, 1, duration: duration) }
    static let quick = ease(0.16)   // hover, press, toggles, status text
    static let menu = ease(0.2)     // popovers, bubbles
    static let enter = ease(0.36)   // entrances, layout changes
}

/// Small keycap for shortcuts.
struct Keycap: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium, design: .monospaced))
            .foregroundStyle(Palette.secondary)
            .padding(.horizontal, 6).frame(height: 20)
            .background(RoundedRectangle(cornerRadius: 5).fill(Palette.raised))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Palette.hairline))
    }
}

/// The flat Altitude glyph for chrome: an up-chevron over a short altimeter tape.
struct AltitudeMark: View {
    var size: CGFloat = 16
    var color: Color = Palette.text
    var body: some View {
        Canvas { ctx, s in
            let w = s.width
            var chevron = Path()
            chevron.move(to: CGPoint(x: w * 0.30, y: w * 0.46))
            chevron.addLine(to: CGPoint(x: w * 0.60, y: w * 0.18))
            chevron.addLine(to: CGPoint(x: w * 0.90, y: w * 0.46))
            ctx.stroke(chevron, with: .color(color), style: StrokeStyle(lineWidth: w * 0.12, lineCap: .round, lineJoin: .round))
            for (i, y) in [0.30, 0.55, 0.80].enumerated() {
                var tick = Path()
                tick.move(to: CGPoint(x: w * 0.06, y: w * y))
                tick.addLine(to: CGPoint(x: w * (i == 0 ? 0.20 : 0.14), y: w * y))
                ctx.stroke(tick, with: .color(color.opacity(i == 0 ? 1 : 0.5)), style: StrokeStyle(lineWidth: w * 0.08, lineCap: .round))
            }
            var trail = Path()
            trail.move(to: CGPoint(x: w * 0.60, y: w * 0.56)); trail.addLine(to: CGPoint(x: w * 0.60, y: w * 0.86))
            ctx.stroke(trail, with: .color(color.opacity(0.5)), style: StrokeStyle(lineWidth: w * 0.10, lineCap: .round, dash: [w * 0.10, w * 0.12]))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Buttons: primary (filled), secondary (raised + hairline), plain (text only). Hover is a surface step, press a small scale.
struct AltButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, plain }
    var kind: Kind = .secondary
    var height: CGFloat = 32
    @State private var hover = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(kind == .primary ? Palette.onPrimary : kind == .plain ? (hover ? Palette.text : Palette.secondary) : Palette.text)
            .padding(.horizontal, kind == .plain ? 4 : 12).frame(height: height)
            .background(RoundedRectangle(cornerRadius: 8).fill(fill))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(kind == .secondary ? Palette.hairline : .clear))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(Rectangle())
            .onHover { h in withAnimation(Motion.quick) { hover = h } }
            .animation(Motion.quick, value: configuration.isPressed)
    }
    @Environment(\.isEnabled) private var isEnabled
    private var fill: Color {
        switch kind {
        case .primary: Palette.primaryFill.opacity(hover ? 0.9 : 1)
        case .secondary: hover ? Palette.raised : Palette.card
        case .plain: .clear
        }
    }
}

extension View {
    /// Card surface: one fill, one hairline, radius 14.
    func card(padding: CGFloat = 20) -> some View {
        self.padding(padding)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.card))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.hairline))
    }
}
