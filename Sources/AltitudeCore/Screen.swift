import AppKit
import CoreGraphics
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

/// One downscaled frame of the main display, ready to send to a model.
public struct Frame: Sendable {
    public let jpeg: Data
    public let pixelSize: CGSize      // size of the JPEG the model sees
    public let screenSize: CGSize     // main display size in points
    public let hash: UInt64           // 8x8 average hash: equal hashes = "screen unchanged"
    public let capturedAt: Date

    public init(jpeg: Data, pixelSize: CGSize, screenSize: CGSize, hash: UInt64, capturedAt: Date) {
        self.jpeg = jpeg; self.pixelSize = pixelSize; self.screenSize = screenSize; self.hash = hash; self.capturedAt = capturedAt
    }

    /// Maps model pixel coordinates back to global screen points.
    public func toScreen(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: x * screenSize.width / pixelSize.width, y: y * screenSize.height / pixelSize.height)
    }
}

public enum Screen {
    public static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }
    public static func requestPermission() { CGRequestScreenCaptureAccess() }

    public static func capture(maxWidth: Int = 1024, quality: Double = 0.55) async throws -> Frame {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let mainID = CGMainDisplayID()
        guard let display = content.displays.first(where: { $0.displayID == mainID }) ?? content.displays.first else {
            throw ProviderError(message: "no display to capture")
        }
        let me = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: me, exceptingWindows: [])
        let cfg = SCStreamConfiguration()
        let scale = min(1.0, Double(maxWidth) / Double(display.width))
        cfg.width = Int(Double(display.width) * scale)
        cfg.height = Int(Double(display.height) * scale)
        cfg.showsCursor = true
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
        return Frame(jpeg: encodeJPEG(image, quality: quality), pixelSize: CGSize(width: image.width, height: image.height),
                     screenSize: CGSize(width: display.width, height: display.height), hash: averageHash(image), capturedAt: Date())
    }

    public static func encodeJPEG(_ image: CGImage, quality: Double) -> Data {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return Data() }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        CGImageDestinationFinalize(dest)
        return data as Data
    }

    /// 64-bit average hash of an 8x8 grayscale thumbnail.
    public static func averageHash(_ image: CGImage) -> UInt64 {
        var px = [UInt8](repeating: 0, count: 64)
        guard let ctx = CGContext(data: &px, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 8,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return 0 }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: 8, height: 8))
        let mean = px.reduce(0) { $0 + Int($1) } / 64
        return px.enumerated().reduce(UInt64(0)) { $1.element > mean ? $0 | (1 << UInt64($1.offset)) : $0 }
    }

    /// Short text context that is far cheaper than pixels: front app and its window titles.
    public static func focusSummary() -> String {
        let app = NSWorkspace.shared.frontmostApplication
        let name = app?.localizedName ?? "unknown"
        let pid = app?.processIdentifier ?? 0
        let list = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
        let titles = list.filter { ($0[kCGWindowOwnerPID as String] as? Int32) == pid && ($0[kCGWindowLayer as String] as? Int) == 0 }
            .compactMap { $0[kCGWindowName as String] as? String }.filter { !$0.isEmpty }.prefix(3)
        return "front app: \(name)" + (titles.isEmpty ? "" : "; windows: " + titles.joined(separator: " | "))
    }
}
