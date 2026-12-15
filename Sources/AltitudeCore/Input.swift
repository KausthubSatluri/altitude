import AppKit
import ApplicationServices
import Carbon.HIToolbox
import CoreGraphics

public enum Gesture: String, Sendable { case move, click, doubleClick, rightClick, drag, scroll, type, key }

/// Synthesizes mouse and keyboard input. Every move is reported to `onCursor` so the app can draw its own agent cursor.
public final class InputDriver: @unchecked Sendable {
    public var speed: ActionSpeed = .balanced
    public var dryRun = false
    public var onCursor: (@Sendable (CGPoint, Gesture) -> Void)?
    private var agentPoint: CGPoint?

    public init() {}

    public static var isTrusted: Bool { AXIsProcessTrusted() }
    public static func requestTrust() {
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }

    public var mouse: CGPoint { CGEvent(source: nil)?.location ?? .zero }

    /// The user always wins: if they moved the mouse away from where we left it, wait until they stop for `quiet` seconds.
    public func yieldToUser(quiet: Double = 1.0, cancelled: () -> Bool) async -> Bool {
        guard !dryRun, let last = agentPoint, hypot(mouse.x - last.x, mouse.y - last.y) > 6 else { return false }
        var still = mouse, stillSince = Date()
        while !cancelled() {
            try? await Task.sleep(nanoseconds: 100_000_000)
            let now = mouse
            if hypot(now.x - still.x, now.y - still.y) > 1 { still = now; stillSince = Date() }
            if Date().timeIntervalSince(stillSince) >= quiet { break }
        }
        agentPoint = mouse
        return true
    }

    public func move(to p: CGPoint) async {
        let from = agentPoint ?? mouse
        let steps = max(1, Int(speed.glide * 60))
        for i in 1...steps {
            let t = Double(i) / Double(steps)
            let e = t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2   // ease-in-out
            let q = CGPoint(x: from.x + (p.x - from.x) * e, y: from.y + (p.y - from.y) * e)
            post(.mouseMoved, q, .left)
            onCursor?(q, .move)
            if steps > 1 { try? await Task.sleep(nanoseconds: UInt64(speed.glide / Double(steps) * 1e9)) }
        }
        agentPoint = p
    }

    public func click(_ p: CGPoint, right: Bool = false, count: Int = 1) async {
        await move(to: p)
        onCursor?(p, right ? .rightClick : (count > 1 ? .doubleClick : .click))
        let (down, up, btn): (CGEventType, CGEventType, CGMouseButton) = right ? (.rightMouseDown, .rightMouseUp, .right) : (.leftMouseDown, .leftMouseUp, .left)
        for n in 1...max(1, count) {
            post(down, p, btn, clickState: n)
            post(up, p, btn, clickState: n)
        }
    }

    public func drag(_ a: CGPoint, _ b: CGPoint) async {
        await move(to: a)
        post(.leftMouseDown, a, .left, clickState: 1)
        let steps = 20
        for i in 1...steps {
            let q = CGPoint(x: a.x + (b.x - a.x) * Double(i) / Double(steps), y: a.y + (b.y - a.y) * Double(i) / Double(steps))
            post(.leftMouseDragged, q, .left)
            onCursor?(q, .drag)
            try? await Task.sleep(nanoseconds: 12_000_000)
        }
        post(.leftMouseUp, b, .left, clickState: 1)
        agentPoint = b
    }

    public func scroll(at p: CGPoint, dy: Int) async {
        await move(to: p)
        onCursor?(p, .scroll)
        guard !dryRun, let e = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: Int32(dy), wheel2: 0, wheel3: 0) else { return }
        e.location = p
        e.post(tap: .cghidEventTap)
    }

    public func type(_ text: String) async {
        if let p = agentPoint { onCursor?(p, .type) }
        guard !dryRun else { return }
        // Chunked unicode typing: one event pair per chunk unless a per-key delay is wanted.
        let chunk = speed.keyDelay == 0 ? 16 : 1
        var units = Array(text.utf16)[...]
        while !units.isEmpty {
            let part = Array(units.prefix(chunk)); units = units.dropFirst(chunk)
            if part == [10] || part == [13] { await key("return"); continue }
            for down in [true, false] {
                guard let e = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down) else { continue }
                e.keyboardSetUnicodeString(stringLength: part.count, unicodeString: part)
                e.post(tap: .cghidEventTap)
            }
            if speed.keyDelay > 0 { try? await Task.sleep(nanoseconds: UInt64(speed.keyDelay * 1e9)) }
        }
    }

    /// Presses a combo like "cmd+shift+t", "return", "esc", "left".
    public func key(_ combo: String) async {
        if let p = agentPoint { onCursor?(p, .key) }
        guard let (code, flags) = Self.parseCombo(combo), !dryRun else { return }
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else { continue }
            e.flags = flags
            e.post(tap: .cghidEventTap)
        }
    }

    public static func parseCombo(_ combo: String) -> (CGKeyCode, CGEventFlags)? {
        var flags: CGEventFlags = []
        var keyName = ""
        for raw in combo.lowercased().split(separator: "+") {
            let part = raw.trimmingCharacters(in: .whitespaces)
            switch part {
            case "cmd", "command", "meta", "super": flags.insert(.maskCommand)
            case "shift": flags.insert(.maskShift)
            case "alt", "option", "opt": flags.insert(.maskAlternate)
            case "ctrl", "control": flags.insert(.maskControl)
            case "fn": flags.insert(.maskSecondaryFn)
            default: keyName = part
            }
        }
        guard let code = keyCodes[keyName] else { return nil }
        return (code, flags)
    }

    static let keyCodes: [String: CGKeyCode] = {
        var m: [String: CGKeyCode] = [
            "return": 36, "enter": 36, "tab": 48, "space": 49, "delete": 51, "backspace": 51, "esc": 53, "escape": 53,
            "forwarddelete": 117, "home": 115, "end": 119, "pageup": 116, "pagedown": 121,
            "left": 123, "right": 124, "down": 125, "up": 126,
            "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100, "f9": 101, "f10": 109, "f11": 103, "f12": 111,
            "-": 27, "=": 24, "[": 33, "]": 30, ";": 41, "'": 39, ",": 43, ".": 47, "/": 44, "\\": 42, "`": 50,
        ]
        let letters = "asdfhgzxcv_bqweryt123465=97-80]ou[ip_lj'k;\\,/nm."
        for (i, ch) in letters.enumerated() where ch != "_" && m[String(ch)] == nil { m[String(ch)] = CGKeyCode(i) }
        return m
    }()

    private func post(_ type: CGEventType, _ p: CGPoint, _ button: CGMouseButton, clickState: Int = 0) {
        guard !dryRun, let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: button) else { return }
        if clickState > 0 { e.setIntegerValueField(.mouseEventClickState, value: Int64(clickState)) }
        e.post(tap: .cghidEventTap)
    }

    /// Opens an app by name ("Safari", "Notes") or a URL.
    @discardableResult
    public static func open(_ target: String) -> Bool {
        if let url = URL(string: target), url.scheme != nil, NSWorkspace.shared.open(url) { return true }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = ["-a", target]
        try? p.run(); p.waitUntilExit()
        return p.terminationStatus == 0
    }
}
