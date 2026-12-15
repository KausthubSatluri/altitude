import AVFoundation
import AppKit
import AltitudeCore
import SwiftUI

/// Borderless, non-activating panel: it can take typing without pulling focus away from the app being driven.
final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

enum Anchor: String { case left, center, right }

/// Owns the top-of-screen overlay (orb + status pill + text field) and keeps it pinned below the menu bar/notch.
@MainActor
final class OverlayController: NSObject, NSWindowDelegate {
    static let shared = OverlayController()
    let model = AppModel.shared
    private(set) var panel: OverlayPanel!
    var anchor: Anchor = Anchor(rawValue: UserDefaults.standard.string(forKey: "overlayAnchor") ?? "") ?? .center
    private var lastEsc = Date.distantPast
    private var keyMonitor: Any?
    private var globalKeyMonitor: Any?
    var focusField: (() -> Void)?

    func setUp() {
        let host = NSHostingController(rootView: OverlayView(controller: self).environmentObject(model))
        host.sizingOptions = [.preferredContentSize]
        let p = OverlayPanel(contentRect: NSRect(x: 0, y: 0, width: 420, height: 120),
                             styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: false)
        p.contentViewController = host
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        p.isMovableByWindowBackground = false
        p.hidesOnDeactivate = false
        p.becomesKeyOnlyIfNeeded = true
        p.delegate = self
        p.title = "Altitude"
        p.setAccessibilityLabel("Altitude overlay")
        panel = p
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in self?.handleKey(e) ?? e }
        // Works only with Accessibility; lets Esc-Esc stop a task while another app has focus.
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] e in
            if e.keyCode == 53 { Task { @MainActor in self?.escPressed() } }
        }
    }

    var isVisible: Bool { panel?.isVisible == true }

    func toggle() { isVisible ? hide() : show(listen: true) }

    /// `listen`: opened by you (shortcut, button, Dock), so start voice if that's on. Scripted opens stay quiet.
    func show(listen: Bool = false) {
        guard let panel else { return }
        model.overlayVisible = true
        reposition(animated: false)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.18; panel.animator().alphaValue = 1 }
        model.log("overlay: show(listen: \(listen)) autoListen=\(model.settings.autoListen) mic=\(AVCaptureDevice.authorizationStatus(for: .audio).rawValue)")
        if listen && model.settings.autoListen && !model.voiceMode && AVCaptureDevice.authorizationStatus(for: .audio) != .denied {
            model.startListening()
        } else if model.settings.keepFocus { panel.makeKey(); focusField?() }
    }

    func hide() {
        guard let panel, panel.isVisible else { return }
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.15; panel.animator().alphaValue = 0 }) { [weak self] in
            Task { @MainActor in self?.panel.orderOut(nil); self?.model.overlayClosed() }
        }
    }

    /// Clicking the pill or orb: switch from voice to typing.
    func focusTyping() {
        if model.voiceMode { model.stopListening() }
        panel.makeKey(); focusField?()
    }

    /// Top edge sits just under the menu bar; `visibleFrame` already excludes the notch area on MacBooks.
    func reposition(animated: Bool) {
        guard let panel else { return }
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
        let vf = screen.visibleFrame
        let size = panel.frame.size
        let margin: CGFloat = 14
        let x: CGFloat
        switch anchor {
        case .left: x = vf.minX + margin
        case .center: x = vf.midX - size.width / 2
        case .right: x = vf.maxX - size.width - margin
        }
        // With the menu bar hidden (full screen) visibleFrame reaches the top edge; the safe area keeps us below the notch.
        let top = min(vf.maxY, screen.frame.maxY - screen.safeAreaInsets.top)
        let frame = NSRect(x: x.rounded(), y: (top - size.height - 4).rounded(), width: size.width, height: size.height)
        panel.setFrame(frame, display: true, animate: animated)
    }

    func windowDidResize(_ notification: Notification) { reposition(animated: false) }

    /// Drag the orb; on release it snaps to the nearest top anchor (left / center / right).
    func drag(to mouse: NSPoint, began: inout NSPoint?) {
        guard let panel else { return }
        if began == nil { began = NSPoint(x: mouse.x - panel.frame.minX, y: 0) }
        panel.setFrameOrigin(NSPoint(x: mouse.x - began!.x, y: panel.frame.minY))
    }

    func endDrag() {
        guard let panel, let screen = panel.screen ?? NSScreen.main else { return }
        let rel = (panel.frame.midX - screen.visibleFrame.minX) / screen.visibleFrame.width
        anchor = rel < 0.33 ? .left : rel > 0.67 ? .right : .center
        UserDefaults.standard.set(anchor.rawValue, forKey: "overlayAnchor")
        reposition(animated: true)
    }

    private func handleKey(_ e: NSEvent) -> NSEvent? {
        let mods = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if mods == .command, e.charactersIgnoringModifiers == "d" { model.toggleVoice(); return nil }
        if e.keyCode == 53 { escPressed(); return e }
        if e.keyCode == 36, model.confirmQuestion != nil, e.window == panel { model.confirm(true); return nil }
        return e
    }

    /// Esc twice within one second stops the task.
    func escPressed() {
        if Date().timeIntervalSince(lastEsc) < 1.0 { model.stop(); lastEsc = .distantPast } else { lastEsc = Date() }
    }
}

// MARK: - Views

struct OverlayView: View {
    let controller: OverlayController
    @EnvironmentObject var model: AppModel
    @State private var draft = ""
    @State private var hovering = false
    @State private var dragStart: NSPoint?
    @FocusState private var fieldFocused: Bool
    @State private var typing = false

    var body: some View {
        VStack(spacing: 8) {
            VStack(spacing: -4) {
                orb.zIndex(1)
                pill
            }
            if let q = model.confirmQuestion { ConfirmCard(question: q).transition(.opacity.combined(with: .offset(y: -6))) }
            if let r = model.reply { ReplyBubble(text: r).transition(.opacity.combined(with: .offset(y: -6))) }
        }
        .padding(.horizontal, 24).padding(.top, 4).padding(.bottom, 24)
        .fixedSize()
        .environment(\.colorScheme, .dark)
        .animation(Motion.menu, value: model.reply)
        .animation(Motion.menu, value: model.confirmQuestion)
        .onHover { h in withAnimation(Motion.quick) { hovering = h } }
        .onAppear { controller.focusField = { withAnimation(Motion.menu) { typing = true } } }
        .onChange(of: fieldFocused) { _, f in if !f && draft.isEmpty { withAnimation(Motion.menu) { typing = false } } }
    }

    var orb: some View {
        ZStack(alignment: .topLeading) {
            Orb(working: model.working, listening: model.voiceMode && !model.muted, level: model.speakingLevel, visible: model.overlayVisible)
                .frame(width: 38, height: 38)
                .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
                    .onChanged { _ in controller.drag(to: NSEvent.mouseLocation, began: &dragStart) }
                    .onEnded { _ in dragStart = nil; controller.endDrag() })
                .onTapGesture { controller.focusTyping() }
                // No .help tooltips in the overlay: SwiftUI's tooltip tracking crashed hit-testing views that change while listening.
                .accessibilityHint("Drag to a top corner. Click to type.")
            if hovering {
                Button { controller.hide() } label: {
                    Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(Palette.secondary)
                        .frame(width: 16, height: 16).background(Circle().fill(Palette.raised))
                        .overlay(Circle().strokeBorder(Palette.hairline))
                }
                .buttonStyle(.plain).offset(x: -8, y: -4).transition(.opacity)
                .accessibilityLabel("Minimize Altitude")
            }
        }
    }

    var pill: some View {
        HStack(spacing: 8) {
            if model.voiceMode {
                Button { model.stopListening() } label: { Waveform(level: model.speakingLevel, active: !model.muted) }
                    .buttonStyle(.plain).accessibilityLabel("Stop listening")
            }
            Group {
                if typing {
                    TextField("", text: $draft, prompt: Text("What should Altitude do").foregroundStyle(Palette.muted))
                        .textFieldStyle(.plain)
                        .focused($fieldFocused)
                        .onSubmit { model.send(draft); draft = "" }
                        .onExitCommand { draft = ""; fieldFocused = false }
                        .frame(width: 280)
                        .onAppear { fieldFocused = true }
                        .accessibilityLabel("Instruction")
                } else {
                    Text(model.status)
                        .contentTransition(.interpolate)
                        .lineLimit(1)
                        .foregroundStyle(Palette.text)
                }
            }
            .font(.system(size: 13, weight: .medium))

            if typing || model.voiceMode {
                Button { model.voiceMode ? model.toggleMute() : model.startListening() } label: {
                    Image(systemName: model.voiceMode ? (model.muted ? "mic.slash.fill" : "mic.fill") : "mic")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(model.muted ? Palette.negative : Palette.secondary)
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.voiceMode ? (model.muted ? "Unmute" : "Mute") : "Start voice")
            }
            if model.working {
                StopButton { model.stop() }.transition(.opacity)
            }
        }
        .padding(.leading, 12).padding(.trailing, model.working ? 4 : 12).padding(.vertical, 4)
        .frame(minHeight: 28)
        .instrumentSurface(Capsule())
        .animation(Motion.menu, value: model.working)
        .animation(Motion.menu, value: model.voiceMode)
        .animation(Motion.quick, value: model.status)
        .onTapGesture { controller.focusTyping() }
    }
}

struct StopButton: View {
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(hover ? Palette.text : Palette.secondary)
                RoundedRectangle(cornerRadius: 2).fill(Palette.onPrimary).frame(width: 6, height: 6)
            }
            .frame(width: 20, height: 20)
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(Motion.quick) { hover = h } }
        .accessibilityLabel("Stop")
    }
}

/// The orb: the Altitude mark in a circle. A level ring while listening, a progress arc while working, still otherwise.
struct Orb: View {
    var working: Bool
    var listening: Bool
    var level: Float
    var visible = true
    static let image = AltitudeLogo.image(size: 38, shape: .circle, scale: 3)

    var body: some View {
        ZStack {
            if listening {
                Circle().strokeBorder(Palette.accent.opacity(0.7), lineWidth: 2)
                    .frame(width: 42, height: 42)
                    .scaleEffect(1 + CGFloat(level) * 0.3)
                    .animation(Motion.quick, value: level)
            }
            if working && visible {
                // Core Animation spins it in the window server: no per-frame work in our process (battery).
                SpinningRing().frame(width: 42, height: 42).allowsHitTesting(false).transition(.opacity)
            }
            Image(nsImage: Self.image)
                .resizable()
                .frame(width: 34, height: 34)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.16)))
                .shadow(color: .black.opacity(0.3), radius: 6, y: 3)
        }
        .frame(width: 38, height: 38)
        .contentShape(Circle())
        .accessibilityLabel(working ? "Altitude is working" : "Altitude")
    }
}

/// Layer-backed view that keeps its sublayers (and a mask) sized to its bounds.
final class LayerHost: NSView {
    override func layout() {
        super.layout()
        for l in layer?.sublayers ?? [] {
            l.bounds = bounds; l.position = CGPoint(x: bounds.midX, y: bounds.midY)
            if let ring = l.mask as? CAShapeLayer { ring.frame = bounds; ring.path = CGPath(ellipseIn: bounds.insetBy(dx: 1, dy: 1), transform: nil) }
        }
    }
}

/// A sky-blue arc fading along its length, rotating while a task runs.
struct SpinningRing: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let v = LayerHost(); v.wantsLayer = true
        let g = CAGradientLayer()
        g.type = .conic
        let sky = NSColor(srgbRed: 0.353, green: 0.663, blue: 1, alpha: 1)
        g.colors = [sky.withAlphaComponent(0), sky.withAlphaComponent(0), sky].map(\.cgColor)
        g.locations = [0, 0.35, 1]
        g.startPoint = CGPoint(x: 0.5, y: 0.5); g.endPoint = CGPoint(x: 0.5, y: 0)
        let ring = CAShapeLayer()
        ring.fillColor = nil; ring.strokeColor = NSColor.black.cgColor; ring.lineWidth = 2
        g.mask = ring
        v.layer?.addSublayer(g)
        let a = CABasicAnimation(keyPath: "transform.rotation.z")
        a.fromValue = 0; a.toValue = -2 * Double.pi; a.duration = 1.2; a.repeatCount = .infinity
        g.add(a, forKey: "spin")
        return v
    }
    func updateNSView(_ v: NSView, context: Context) {}
}

struct Waveform: View {
    var level: Float
    var active: Bool
    private let weights: [CGFloat] = [0.45, 0.8, 1.0, 0.7, 0.4]
    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<5, id: \.self) { i in
                Capsule()
                    .fill(active ? Palette.accent : Palette.muted)
                    .frame(width: 2.5, height: 4 + CGFloat(active ? level : 0) * 14 * weights[i])
            }
        }
        .frame(width: 22, height: 20)
        .animation(Motion.quick, value: level)
    }
}

struct ConfirmCard: View {
    let question: String
    @EnvironmentObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(question).font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Spacer()
                Button("Cancel") { model.confirm(false) }.buttonStyle(AltButtonStyle(kind: .secondary, height: 28))
                Button { model.confirm(true) } label: { HStack(spacing: 6) { Text("Continue"); Text("⏎").opacity(0.6) } }
                    .buttonStyle(AltButtonStyle(kind: .primary, height: 28)).keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 320)
        .instrumentSurface(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct ReplyBubble: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(Palette.text)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 16).padding(.vertical, 12)
            .frame(maxWidth: 380, alignment: .leading)
            .instrumentSurface(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .textSelection(.enabled)
    }
}

extension View {
    /// Overlay surface: dark glass over any wallpaper, one hairline, a soft neutral shadow.
    func instrumentSurface<S: InsettableShape>(_ shape: S) -> some View {
        self.background(shape.fill(.ultraThinMaterial))
            .background(shape.fill(Palette.page.opacity(0.7)))
            .overlay(shape.strokeBorder(.white.opacity(0.1)))
            .clipShape(shape)
            .shadow(color: .black.opacity(0.28), radius: 16, y: 6)
    }
}
