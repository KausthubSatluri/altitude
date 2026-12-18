import AltitudeCore
import AppKit
import SwiftUI

/// "Drag Daedalus into the list" helper: opens the right System Settings pane and floats a small panel
/// next to it holding a draggable Daedalus.app tile. Closes itself once the permission is granted.
@MainActor
final class PermissionHelper {
    enum Kind: String { case accessibility = "Accessibility", screen = "Screen Recording" }
    static let shared = PermissionHelper()
    private var panel: NSPanel?
    private var timer: Timer?

    func request(_ kind: Kind) {
        // Ask the system first: this usually adds Daedalus to the list and shows macOS's own prompt.
        switch kind {
        case .accessibility: InputDriver.requestTrust()
        case .screen: Screen.requestPermission()
        }
        let pane = kind == .accessibility ? "Privacy_Accessibility" : "Privacy_ScreenCapture"
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
        show(kind)
    }

    static func granted(_ kind: Kind) -> Bool { kind == .accessibility ? InputDriver.isTrusted : Screen.hasPermission }

    private func show(_ kind: Kind) {
        close()
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 340, height: 170),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = true
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.isMovableByWindowBackground = true
        let host = NSHostingView(rootView: DragHelperView(kind: kind, close: { [weak self] in self?.close() }))
        p.contentView = host
        p.setContentSize(host.fittingSize)   // fit the reset button instead of clipping it
        panel = p
        place(p)
        p.orderFrontRegardless()
        // Settings opens a moment later; follow it, and watch for the grant (1 Hz, only while the helper is up).
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let p = self.panel else { return }
                self.place(p)
                if Self.granted(kind) { NotificationCenter.default.post(name: .altitudePermissionGranted, object: nil) }
            }
        }
    }

    func close() {
        timer?.invalidate(); timer = nil
        panel?.orderOut(nil); panel = nil
    }

    /// Below the System Settings window if we can see it, else bottom center of the main screen.
    private func place(_ p: NSPanel) {
        guard let screen = NSScreen.screens.first else { return }
        let size = p.frame.size
        var origin = NSPoint(x: screen.frame.midX - size.width / 2, y: screen.visibleFrame.minY + 80)
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        if let w = list.first(where: { ($0[kCGWindowOwnerName as String] as? String) == "System Settings" && ($0[kCGWindowLayer as String] as? Int) == 0 }),
           let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b) {
            // CG window bounds are top-left based; flip to AppKit's bottom-left.
            let bottom = screen.frame.maxY - r.maxY
            origin = NSPoint(x: r.midX - size.width / 2, y: max(screen.visibleFrame.minY + 8, bottom - size.height - 12))
        }
        if p.frame.origin != origin { p.setFrameOrigin(origin) }
    }

    /// For a switch that's on but not detected: macOS kept the grant for an older build of Daedalus.
    /// Clearing Daedalus's entries (only its own) lets the next request start fresh.
    static func resetAndRelaunch() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        p.arguments = ["reset", "All", Bundle.main.bundleIdentifier ?? "dev.altitude.Altitude"]
        try? p.run(); p.waitUntilExit()
        relaunch()
    }

    /// Screen Recording only takes effect after a relaunch.
    static func relaunch() {
        let path = Bundle.main.bundlePath
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", path]
        try? p.run()
        NSApp.terminate(nil)
    }
}

extension Notification.Name { static let altitudePermissionGranted = Notification.Name("altitudePermissionGranted") }

struct DragHelperView: View {
    let kind: PermissionHelper.Kind
    let close: () -> Void
    @State private var granted = false
    @State private var bob = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(granted ? "\(kind.rawValue) is on" : "Drag Daedalus into the \(kind.rawValue) list")
                    .font(.system(size: 13, weight: .medium))
                Spacer()
                Button(action: close) { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Palette.muted).frame(width: 20, height: 20).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("Close")
            }
            HStack(spacing: 12) {
                // The tile is a real file drag of Daedalus.app; System Settings accepts it as "add app".
                HStack(spacing: 8) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)).resizable().frame(width: 36, height: 36)
                    Text("Daedalus").font(.system(size: 13, weight: .medium))
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 10).fill(Palette.raised))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.accent.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
                .onDrag { NSItemProvider(object: Bundle.main.bundleURL as NSURL) }
                .help("Drag into the list in System Settings")
                .accessibilityLabel("Daedalus app. Drag into the System Settings list.")
                Image(systemName: granted ? "checkmark.circle.fill" : "arrow.up")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(granted ? Palette.positive : Palette.muted)
                    .offset(y: granted || !bob ? 0 : -4)
                    .animation(granted ? Motion.quick : .easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: bob)   // points the way to drag
                Spacer()
            }
            Text(granted ? (kind == .screen ? "Reopen Daedalus so it can see the screen." : "All set.")
                 : "Already listed? Just switch it on.")
                .font(.system(size: 12)).foregroundStyle(Palette.secondary)
            if kind == .screen {   // macOS often reports the grant only after a relaunch, so offer it right away
                Button(granted ? "Reopen Daedalus" : "Switched it on? Reopen Daedalus") { PermissionHelper.relaunch() }
                    .buttonStyle(AltButtonStyle(kind: .primary, height: 28))
            }
            if !granted {
                Button("On but not detected? Reset and reopen") { PermissionHelper.resetAndRelaunch() }
                    .buttonStyle(AltButtonStyle(kind: .plain, height: 24))
                    .accessibilityHint("Clears Daedalus's old permission entries, then reopens it so you can allow it again")
            }
        }
        .padding(16)
        .frame(width: 340)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.card))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.hairline))
        .tint(Palette.accent)
        .onAppear { bob = true }
        .onReceive(NotificationCenter.default.publisher(for: .altitudePermissionGranted)) { _ in
            guard !granted else { return }
            withAnimation(Motion.menu) { granted = true }
            if kind == .accessibility { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: close) }
        }
    }
}
