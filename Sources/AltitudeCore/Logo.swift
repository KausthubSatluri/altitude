import AppKit
import CoreGraphics

/// The Altitude mark, drawn in code so the app icon, the overlay orb and the CLI renderer all share one source.
/// Concept "free fall": a bright open sky over a cloud bank, with a bold forward-leaning chevron glowing ice blue
/// and speed streaks trailing behind it.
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

        // Speed streaks trailing behind the mark (lower left), fading out.
        ctx.setLineCap(.round)
        for (i, (x0, y0, len)) in [(0.06, 0.40, 0.22), (0.10, 0.26, 0.30), (0.22, 0.17, 0.20)].enumerated() {
            let a = CGPoint(x: rect.minX + w * x0, y: rect.minY + w * y0)
            let d = len / 1.41
            let b = CGPoint(x: a.x + w * d, y: a.y + w * d)
            let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [c(255, 255, 255, 0), c(235, 250, 255, 0.85 - Double(i) * 0.12)] as CFArray, locations: [0, 1])!
            ctx.saveGState()
            ctx.setLineWidth(w * (0.030 - Double(i) * 0.005))
            ctx.move(to: a); ctx.addLine(to: b); ctx.replacePathWithStrokedPath(); ctx.clip()
            ctx.drawLinearGradient(g, start: a, end: b, options: [])
            ctx.restoreGState()
        }

        // The mark: a bold, forward-leaning chevron, glowing ice blue.
        let slant: CGFloat = 0.20                       // italic lean
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + w * (x + slant * (y - 0.5)), y: rect.minY + w * y) }
        let mark = CGMutablePath()
        mark.move(to: p(0.27, 0.34)); mark.addLine(to: p(0.50, 0.76)); mark.addLine(to: p(0.73, 0.34))
        let stroke = mark.copy(strokingWithWidth: w * 0.125, lineCap: .round, lineJoin: .round, miterLimit: 4)
        ctx.saveGState()                                // outer bloom
        ctx.setShadow(offset: .zero, blur: w * 0.11 * glow, color: c(150, 225, 255, 1))
        ctx.addPath(stroke); ctx.setFillColor(c(190, 236, 255)); ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState()                                // inner: white core shading to ice blue
        ctx.addPath(stroke); ctx.clip()
        let ice = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [c(255, 255, 255), c(200, 240, 255), c(150, 214, 255)] as CFArray, locations: [0, 0.55, 1])!
        ctx.drawLinearGradient(ice, start: p(0.5, 0.78), end: p(0.5, 0.30), options: [])
        ctx.restoreGState()

        // Glass rim.
        ctx.addPath(outline); ctx.setStrokeColor(c(255, 255, 255, 0.16)); ctx.setLineWidth(s * 0.006); ctx.strokePath()
        ctx.restoreGState()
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
