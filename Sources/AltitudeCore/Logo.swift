import AppKit
import CoreGraphics

/// The Altitude mark, drawn in code so the app icon, the overlay orb and the CLI renderer all share one source.
/// Concept "high-altitude limb": a dark stratospheric sky, the glowing curve of the Earth's limb near the base,
/// an ascent trail rising from it to a rounded up-chevron, and a faint altimeter tape on the left.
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

        // Sky: darker the higher you go (CG y-up: top of rect is maxY).
        let sky = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [
            c(9, 10, 38), c(26, 30, 92), c(38, 78, 170), c(64, 150, 222),
        ] as CFArray, locations: [0, 0.38, 0.72, 1])!
        ctx.drawLinearGradient(sky, start: CGPoint(x: rect.midX, y: rect.maxY), end: CGPoint(x: rect.midX, y: rect.minY), options: [.drawsAfterEndLocation])

        // A few faint stars in the upper sky.
        for (fx, fy, r) in [(0.33, 0.86, 0.006), (0.74, 0.88, 0.005), (0.86, 0.64, 0.006), (0.47, 0.93, 0.004), (0.80, 0.78, 0.0035)] {
            ctx.setFillColor(c(255, 255, 255, 0.55))
            ctx.fillEllipse(in: CGRect(x: rect.minX + w * fx - w * r, y: rect.minY + w * fy - w * r, width: 2 * w * r, height: 2 * w * r))
        }

        // Earth's limb: a very large circle whose top edge glows near the base.
        let R = w * 1.55
        let earthCenter = CGPoint(x: rect.midX, y: rect.minY + w * 0.255 - R)
        let atmosphere = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [
            c(150, 230, 255, 0.0), c(150, 230, 255, 0.55 * glow), c(255, 255, 255, 0.95), c(120, 200, 255, 0.0),
        ] as CFArray, locations: [0, 0.80, 0.93, 1])!
        ctx.drawRadialGradient(atmosphere, startCenter: earthCenter, startRadius: R * 0.94, endCenter: earthCenter, endRadius: R * 1.045, options: [])
        let earth = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [c(4, 8, 30), c(10, 24, 66)] as CFArray, locations: [0, 1])!
        ctx.saveGState()
        ctx.addEllipse(in: CGRect(x: earthCenter.x - R, y: earthCenter.y - R, width: 2 * R, height: 2 * R)); ctx.clip()
        ctx.drawLinearGradient(earth, start: CGPoint(x: rect.midX, y: rect.minY), end: CGPoint(x: rect.midX, y: earthCenter.y + R), options: [])
        ctx.restoreGState()

        // Altimeter tape on the left; its top tick marks the level the chevron has reached.
        let tapeX = rect.minX + w * 0.17
        let levels = 7
        for i in 0..<levels {
            let y = rect.minY + w * (0.32 + Double(i) * 0.074)
            let top = i == levels - 1, major = i % 2 == 0
            ctx.setStrokeColor(top ? c(170, 235, 255, 0.95) : c(200, 230, 255, major ? 0.40 : 0.22))
            ctx.setLineWidth(w * (top ? 0.016 : major ? 0.011 : 0.008)); ctx.setLineCap(.round)
            ctx.move(to: CGPoint(x: tapeX, y: y)); ctx.addLine(to: CGPoint(x: tapeX + w * (top ? 0.10 : major ? 0.065 : 0.038), y: y)); ctx.strokePath()
        }

        // Contrail: rounded dashes rising from the limb, fading as they fall behind.
        let cx = rect.midX + w * 0.06
        for (i, (y0, y1)) in [(0.30, 0.36), (0.41, 0.49), (0.54, 0.64)].enumerated() {
            ctx.setStrokeColor(c(200, 240, 255, 0.28 + Double(i) * 0.3))
            ctx.setLineWidth(w * (0.026 + Double(i) * 0.004)); ctx.setLineCap(.round)
            ctx.move(to: CGPoint(x: cx, y: rect.minY + w * y0)); ctx.addLine(to: CGPoint(x: cx, y: rect.minY + w * y1)); ctx.strokePath()
        }

        // Rounded up-chevron at the head of the climb, level with the top tick, with a soft glow.
        let tip = CGPoint(x: cx, y: rect.minY + w * 0.80)
        let arm = w * 0.15
        let chevron = CGMutablePath()
        chevron.move(to: CGPoint(x: tip.x - arm, y: tip.y - arm * 0.85))
        chevron.addLine(to: tip)
        chevron.addLine(to: CGPoint(x: tip.x + arm, y: tip.y - arm * 0.85))
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: w * 0.05 * glow, color: c(140, 220, 255, 0.9))
        ctx.addPath(chevron); ctx.setStrokeColor(c(255, 255, 255)); ctx.setLineWidth(w * 0.056)
        ctx.setLineCap(.round); ctx.setLineJoin(.round); ctx.strokePath()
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
