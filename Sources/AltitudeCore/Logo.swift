import AppKit
import CoreGraphics

/// The Daedalus mark, drawn in code so the app icon, the overlay orb and the CLI renderer all share one source.
/// Concept: the wing Daedalus built, five pale feathers sweeping up from the clouds toward a low golden sun.
public enum AltitudeLogo {
    public enum Shape { case squircle, circle }

    static func c(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor { CGColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a) }

    public static func draw(in ctx: CGContext, size s: CGFloat, shape: Shape = .squircle, glow: CGFloat = 1) {
        ctx.saveGState()
        let inset: CGFloat = shape == .squircle ? s * 0.098 : 0          // macOS icon grid: 824/1024 tile
        let rect = CGRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
        let w = rect.width
        let outline: CGPath = shape == .squircle
            ? CGPath(roundedRect: rect, cornerWidth: w * 0.225, cornerHeight: w * 0.225, transform: nil)
            : CGPath(ellipseIn: rect, transform: nil)

        if shape == .squircle {   // soft drop shadow under the tile
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.012), blur: s * 0.03, color: c(10, 12, 40, 0.45))
            ctx.addPath(outline); ctx.setFillColor(c(12, 14, 44)); ctx.fillPath()
            ctx.restoreGState()
        }
        ctx.addPath(outline); ctx.clip()

        // Sky: a bright, open daytime blue, palest near the top.
        let sky = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [
            c(120, 196, 255), c(46, 128, 238), c(18, 60, 178), c(10, 28, 104),
        ] as CFArray, locations: [0, 0.38, 0.75, 1])!
        ctx.drawLinearGradient(sky, start: CGPoint(x: rect.midX, y: rect.maxY), end: CGPoint(x: rect.midX, y: rect.minY), options: [.drawsAfterEndLocation])

        // The sun he warned about, warm in the upper right.
        let sun = CGPoint(x: rect.minX + w * 0.82, y: rect.minY + w * 0.79)
        let warm = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [c(255, 214, 120, 0.9), c(255, 170, 70, 0.35), c(255, 160, 80, 0)] as CFArray, locations: [0, 0.35, 1])!
        ctx.saveGState(); ctx.setBlendMode(.screen)   // light added to the sky, not paint over it
        ctx.drawRadialGradient(warm, startCenter: sun, startRadius: 0, endCenter: sun, endRadius: w * 0.42, options: [])
        ctx.restoreGState()
        ctx.setFillColor(c(255, 240, 190)); ctx.fillEllipse(in: CGRect(x: sun.x - w * 0.105, y: sun.y - w * 0.105, width: w * 0.21, height: w * 0.21))

        // Soft cloud bank far below.
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: w * 0.05, color: c(200, 230, 255, 0.9))
        ctx.setFillColor(c(236, 246, 255, 0.92))
        for (fx, fy, r) in [(0.02, 0.05, 0.12), (0.14, 0.09, 0.10), (0.26, 0.05, 0.11), (0.38, 0.10, 0.09), (0.50, 0.06, 0.12), (0.62, 0.11, 0.10),
                            (0.75, 0.06, 0.12), (0.88, 0.10, 0.10), (0.99, 0.05, 0.12), (0.20, -0.04, 0.14), (0.55, -0.05, 0.15), (0.85, -0.04, 0.14), (0.36, -0.03, 0.14), (0.70, -0.03, 0.14)] {
            ctx.addEllipse(in: CGRect(x: rect.minX + w * (fx - r), y: rect.minY + w * (fy - r), width: 2 * w * r, height: 2 * w * r))
        }
        ctx.fillPath()   // one shape, so the puffs merge without seams
        ctx.restoreGState()

        // The wing: feathers fanned from the shoulder at the lower left, the longest on top, each curving up to its tip.
        for path in wing(in: rect).reversed() {
            ctx.saveGState()                            // a soft blue edge keeps the feathers apart
            ctx.setShadow(offset: CGSize(width: 0, height: -w * 0.008), blur: w * 0.035 * glow, color: c(8, 40, 130, 0.75))
            ctx.addPath(path); ctx.setFillColor(c(225, 243, 255)); ctx.fillPath()
            ctx.restoreGState()
            ctx.saveGState()
            ctx.addPath(path); ctx.clip()
            let ice = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [c(150, 208, 255), c(232, 246, 255), c(255, 255, 255), c(255, 236, 196)] as CFArray, locations: [0, 0.45, 0.78, 1])!
            ctx.drawLinearGradient(ice, start: CGPoint(x: rect.minX + w * 0.20, y: rect.minY + w * 0.24), end: CGPoint(x: rect.minX + w * 0.82, y: rect.minY + w * 0.84), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            ctx.restoreGState()
        }

        // Glass rim.
        ctx.addPath(outline); ctx.setStrokeColor(c(255, 255, 255, 0.16)); ctx.setLineWidth(s * 0.006); ctx.strokePath()
        ctx.restoreGState()
    }

    /// The five feathers, longest first, for a square drawn bottom-up.
    public static func wing(in rect: CGRect) -> [CGPath] {
        let w = rect.width
        func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: rect.minX + w * x, y: rect.minY + w * y) }
        // Root, direction in degrees, length, width.
        let feathers: [(Double, Double, Double, Double, Double)] = [
            (0.20, 0.30, 50, 0.72, 0.135), (0.235, 0.275, 37, 0.645, 0.125), (0.27, 0.25, 25, 0.55, 0.115), (0.30, 0.225, 14, 0.44, 0.10), (0.32, 0.20, 4, 0.32, 0.085),
        ]
        return feathers.map { x, y, deg, len, wide in
            let t = deg * .pi / 180, dx = cos(t), dy = sin(t)
            // Along the feather (u) and across it (v), bowed so the tip turns upward.
            func at(_ u: Double, _ v: Double) -> CGPoint { pt(x + 0.02 + dx * u * len - dy * (v * wide + bow(u)), y + 0.045 + dy * u * len + dx * (v * wide + bow(u))) }
            func bow(_ u: Double) -> Double { 0.16 * len * (u * u - u * 0.75) }
            let q = CGMutablePath()
            q.move(to: at(0, 0))
            q.addCurve(to: at(1, 0.05), control1: at(0.22, 0.62), control2: at(0.78, 0.62))
            q.addCurve(to: at(0, 0), control1: at(0.92, -0.62), control2: at(0.30, -0.66))
            q.closeSubpath()
            return q
        }
    }

    public static func image(size: CGFloat, shape: Shape = .squircle, scale: CGFloat = 2) -> NSImage {
        let px = Int(size * scale)
        guard let cg = cgImage(pixels: px, shape: shape) else { return NSImage() }
        return NSImage(cgImage: cg, size: NSSize(width: size, height: size))
    }

    public static func cgImage(pixels: Int, shape: Shape = .squircle) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        draw(in: ctx, size: CGFloat(pixels), shape: shape)
        return ctx.makeImage()
    }

    public static func writePNG(_ path: String, pixels: Int, shape: Shape = .squircle) -> Bool {
        guard let img = cgImage(pixels: pixels, shape: shape),
              let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(dest, img, nil)
        return CGImageDestinationFinalize(dest)
    }
}
