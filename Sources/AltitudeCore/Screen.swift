import AppKit
import CoreGraphics
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

/// One downscaled frame of one display, ready to send to a model.
public struct Frame: Sendable {
    public let jpeg: Data
    public let pixelSize: CGSize      // size of the JPEG the model sees
    public let screenSize: CGSize     // the display's size in points
    public let hash: UInt64           // hash of every pixel: equal hashes = "screen unchanged"
    public let capturedAt: Date
    public var origin: CGPoint = .zero   // the display's top-left corner in global points (non-zero on a second display)
    public var displayID: UInt32 = 0

    public init(jpeg: Data, pixelSize: CGSize, screenSize: CGSize, hash: UInt64, capturedAt: Date, origin: CGPoint = .zero, displayID: UInt32 = 0) {
        self.jpeg = jpeg; self.pixelSize = pixelSize; self.screenSize = screenSize; self.hash = hash; self.capturedAt = capturedAt
        self.origin = origin; self.displayID = displayID
    }

    /// Maps model pixel coordinates back to global screen points.
    public func toScreen(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: origin.x + x * screenSize.width / pixelSize.width, y: origin.y + y * screenSize.height / pixelSize.height)
    }

    /// Maps 0–1000 normalized coordinates (Gemini's native space) back to global screen points.
    public func toScreenNormalized(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: origin.x + x * screenSize.width / 1000, y: origin.y + y * screenSize.height / 1000)
    }
}

public enum Screen {
    public static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }
    public static func requestPermission() { CGRequestScreenCaptureAccess() }

    /// One connected display as the model is told about it.
    public struct DisplayInfo: Sendable {
        public let number: Int                 // 1-based, the laptop screen first
        public let id: CGDirectDisplayID
        public let name: String                // "laptop screen" or "monitor (LF27T35)"
        public let bounds: CGRect              // global points
        public let windows: [String]           // visible windows on it: "App — title"
    }

    /// Connected displays, the built-in one first, each with the windows visible on it.
    public static func displays() -> [DisplayInfo] {
        let screens = NSScreen.screens.compactMap { sc -> (CGDirectDisplayID, String)? in
            guard let id = sc.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return nil }
            return (id, CGDisplayIsBuiltin(id) != 0 ? "laptop screen" : "monitor (\(sc.localizedName))")
        }.sorted { CGDisplayIsBuiltin($0.0) > CGDisplayIsBuiltin($1.0) }
        let me = getpid()
        let wins = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
        return screens.enumerated().map { i, s in
            let b = CGDisplayBounds(s.0)
            let here = wins.compactMap { w -> String? in
                guard (w[kCGWindowLayer as String] as? Int) == 0, (w[kCGWindowOwnerPID as String] as? pid_t) != me,
                      let d = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: d),
                      r.width > 60, r.height > 60, b.contains(CGPoint(x: r.midX, y: r.midY)) else { return nil }
                let app = w[kCGWindowOwnerName as String] as? String ?? "?"
                let title = (w[kCGWindowName as String] as? String).map { String($0.prefix(40)) } ?? ""
                return title.isEmpty ? app : "\(app) — \(title)"
            }
            return DisplayInfo(number: i + 1, id: s.0, name: s.1, bounds: b, windows: Array(here.prefix(12)))
        }
    }

    /// Open apps without a window in view: hidden, minimized, or on another desktop.
    public static func appsOutOfView() -> [String] {
        let wins = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
        let seen = Set(wins.filter { ($0[kCGWindowLayer as String] as? Int) == 0 }.compactMap { $0[kCGWindowOwnerPID as String] as? pid_t })
        return NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.processIdentifier != getpid() && !seen.contains($0.processIdentifier) }
            .compactMap(\.localizedName).filter { $0 != "Finder" }
    }

    /// The display under a global point (the pointer by default).
    public static func displayID(at p: CGPoint? = nil) -> CGDirectDisplayID {
        var ids = [CGDirectDisplayID](repeating: 0, count: 4), n: UInt32 = 0
        CGGetDisplaysWithPoint(p ?? CGEvent(source: nil)?.location ?? .zero, 4, &ids, &n)
        return n > 0 ? ids[0] : CGMainDisplayID()
    }

    /// `display`: capture that one (else the one under the pointer, or the main one if that is black).
    /// `region`: a zoomed, sharper view of this rectangle (global points) instead of the whole display.
    public static func capture(maxWidth: Int = 1024, quality: Double = 0.8, display chosen: CGDirectDisplayID? = nil,
                               region: CGRect? = nil) async throws -> Frame {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        // The display you're working on: the one under the pointer (the agent's own cursor keeps it there while it acts).
        let wanted = chosen ?? (region.map { displayID(at: CGPoint(x: $0.midX, y: $0.midY)) } ?? displayID())
        guard var display = content.displays.first(where: { $0.displayID == wanted }) ?? content.displays.first(where: { $0.displayID == CGMainDisplayID() })
                ?? content.displays.first else {
            throw ProviderError(message: "no display to capture")
        }
        let me = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        func shoot(_ display: SCDisplay) async throws -> CGImage {
            let filter = SCContentFilter(display: display, excludingApplications: me, exceptingWindows: [])
            let cfg = SCStreamConfiguration()
            let scale = min(1.0, Double(maxWidth) / Double(display.width))
            cfg.width = Int(Double(display.width) * scale)
            cfg.height = Int(Double(display.height) * scale)
            cfg.showsCursor = true
            return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
        }
        if let region {   // zoom: the area at up to 2x detail, mapped so coordinates in it click the right spot
            let origin = CGDisplayBounds(display.displayID).origin
            let local = region.offsetBy(dx: -origin.x, dy: -origin.y).intersection(CGRect(x: 0, y: 0, width: display.width, height: display.height))
            guard !local.isEmpty else { throw ProviderError(message: "zoom area is off the screen") }
            let filter = SCContentFilter(display: display, excludingApplications: me, exceptingWindows: [])
            let cfg = SCStreamConfiguration()
            cfg.sourceRect = local
            let scale = min(2.0, Double(maxWidth) / local.width)
            cfg.width = Int(local.width * scale); cfg.height = Int(local.height * scale)
            cfg.showsCursor = true
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
            return Frame(jpeg: encodeJPEG(image, quality: quality), pixelSize: CGSize(width: image.width, height: image.height),
                         screenSize: local.size, hash: contentHash(image), capturedAt: Date(),
                         origin: CGPoint(x: origin.x + local.minX, y: origin.y + local.minY), displayID: display.displayID)
        }
        var image = try await shoot(display)
        // A monitor that's off or asleep captures as solid black: with the pointer parked there the model was
        // blind ("Zen won't show a window"). Use the main display instead.
        if chosen == nil, isBlank(image), display.displayID != CGMainDisplayID(), let main = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) {
            display = main
            image = try await shoot(main)
        }
        return Frame(jpeg: encodeJPEG(image, quality: quality), pixelSize: CGSize(width: image.width, height: image.height),
                     screenSize: CGSize(width: display.width, height: display.height), hash: contentHash(image), capturedAt: Date(),
                     origin: CGDisplayBounds(display.displayID).origin, displayID: display.displayID)
    }

    /// True when every sampled pixel is near black.
    public static func isBlank(_ image: CGImage) -> Bool {
        guard let data = image.dataProvider?.data as Data?, !data.isEmpty else { return false }
        let step = max(4, data.count / 4000) & ~3
        var i = 0
        while i + 2 < data.count {
            if data[i] > 12 || data[i + 1] > 12 || data[i + 2] > 12 { return false }
            i += step
        }
        return true
    }

    public static func encodeJPEG(_ image: CGImage, quality: Double) -> Data {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return Data() }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        CGImageDestinationFinalize(dest)
        return data as Data
    }

    /// 64-bit average hash of an 8x8 grayscale thumbnail.
    /// Exact: any changed pixel changes it. (An 8x8 average hash missed small changes like a calculator's new digits,
    /// so the model was told the screen hadn't changed.)
    public static func contentHash(_ image: CGImage) -> UInt64 {
        guard let data = image.dataProvider?.data as Data? else { return UInt64.random(in: 1...UInt64.max) }   // unknown = changed
        var h = Hasher(); h.combine(data)
        return UInt64(bitPattern: Int64(h.finalize()))
    }

    /// Short text context that is far cheaper than pixels: front app and its window titles.
    public static func focusSummary() -> String {
        // Daedalus's own panel isn't the app you're working in: name the app whose window is on top instead.
        let app = InputDriver.appInFront()
        let name = app?.localizedName ?? "unknown"
        let pid = app?.processIdentifier ?? 0
        let list = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
        let titles = list.filter { ($0[kCGWindowOwnerPID as String] as? Int32) == pid && ($0[kCGWindowLayer as String] as? Int) == 0 }
            .compactMap { $0[kCGWindowName as String] as? String }.filter { !$0.isEmpty }.prefix(3)
        return "front app: \(name)" + (titles.isEmpty ? "" : "; windows: " + titles.joined(separator: " | "))
    }
}
