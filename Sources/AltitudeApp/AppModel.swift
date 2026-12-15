import AVFoundation
import AppKit
import AltitudeCore
import SwiftUI

/// App-wide state. Everything heavy (Whisper, Kokoro) loads on demand and unloads after idle time,
/// so a closed overlay costs no CPU and little RAM (battery- and 8 GB-friendly).
@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published var settings = Settings.load() { didSet { settings.save(); applySettings() } }
    @Published var status = "Ready"
    @Published var working = false
    @Published var voiceMode = false        // true = mic listening, false = typing
    @Published var muted = false
    @Published var speakingLevel: Float = 0
    @Published var userSpeaking = false
    @Published var reply: String?
    @Published var confirmQuestion: String?
    @Published var annotations: [Annotation] = []
    @Published var textColor: Color = .white
    @Published var labelBackground: Color = .clear
    @Published var cursor: CGPoint?
    @Published var cursorPress = false
    let store = ConversationStore()
    @Published var conversations: [Conversation] = []   // most recently updated first
    @Published var currentID: UUID? { didSet { UserDefaults.standard.set(currentID?.uuidString, forKey: "currentConversation") } }
    @Published var pane: Pane = Pane(rawValue: UserDefaults.standard.string(forKey: "pane") ?? "") ?? .home   // `-pane Conversation` opens there
    var current: Conversation? { conversations.first { $0.id == currentID } }
    private var currentIndex: Int? { conversations.firstIndex { $0.id == currentID } }
    private var runTokenBase = 0
    @Published var sessionTokens = 0
    @Published var lastFirstToken: Double?
    @Published var overlayVisible = false

    let speaker = Speaker()
    private(set) var agent: Agent!
    private var listener: Listener?
    private var whisper: Whisper?
    private var unloadVoice: DispatchWorkItem?
    private var unloadTTS: DispatchWorkItem?
    private var replyHide: DispatchWorkItem?

    static var lowMemory: Bool { ProcessInfo.processInfo.physicalMemory <= 8 << 30 }

    init() {
        if Self.lowMemory && settings.sttModel.contains("small") { settings.sttModel = "ggml-base.en-q5_1.bin" }
        store.migrate(runsFile: Paths.support.appendingPathComponent("runs.json"), contextFile: Paths.support.appendingPathComponent("conversation.json"))
        conversations = store.loadAll()
        let saved = UserDefaults.standard.string(forKey: "currentConversation").flatMap(UUID.init(uuidString:))
        currentID = conversations.contains { $0.id == saved } ? saved : nil
        rebuildAgent()
        speaker.onError = { [weak self] msg in Task { @MainActor in self?.show(reply: "Spoken status is off: \(msg)") } }
    }

    func applySettings() {
        speaker.voice = settings.ttsVoice; speaker.speed = settings.ttsSpeed; speaker.enabled = settings.ttsEnabled
        agent?.settings = settings
        agent?.input.speed = settings.actionSpeed
    }

    func rebuildAgent() {
        agent?.stop()
        let a = Agent(settings: settings, speaker: speaker)
        a.onEvent = { [weak self] e in Task { @MainActor in self?.handle(e) } }
        a.input.onCursor = { [weak self] p, g in Task { @MainActor in self?.moveCursor(p, g) } }
        agent = a
        a.switchContext(to: currentID.map(store.contextFile))
        applySettings()
    }

    // MARK: Agent events

    /// `ALTITUDE_EVENT_LOG=<file>`: append every agent event (end-to-end tests).
    private let eventLog: FileHandle? = {
        guard let path = ProcessInfo.processInfo.environment["ALTITUDE_EVENT_LOG"] else { return nil }
        if !FileManager.default.fileExists(atPath: path) { FileManager.default.createFile(atPath: path, contents: nil) }
        return FileHandle(forWritingAtPath: path)
    }()

    func log(_ line: String) {
        guard let eventLog else { return }
        eventLog.seekToEndOfFile(); eventLog.write(Data("\(String(format: "%.2f", Date().timeIntervalSince1970)) \(line)\n".utf8))
    }

    func handle(_ e: AgentEvent) {
        log("\(e)")
        switch e {
        case .status(let s): withAnimation(Motion.quick) { status = s }; record(s, action: false)
        case .say(let s): show(reply: s); updateRun { $0.reply = s }
        case .working(let w):
            withAnimation(Motion.quick) { working = w }
            if !w { scheduleTTSUnload(); finishRun() }
        case .action(let a): record(a, action: true)
        case .annotate(let a): withAnimation(Motion.enter) { annotations.append(a) }
        case .check(let i):
            if let idx = annotations.lastIndex(where: { $0.kind == .checklist }) { _ = withAnimation(Motion.quick) { annotations[idx].checked.insert(i) } }
        case .clearAnnotations: withAnimation(.easeOut(duration: 0.2)) { annotations.removeAll() }
        case .style(let t, let b):
            if let t, let c = Color(hex: t) { textColor = c }
            if let b, let c = Color(hex: b) { labelBackground = c }
        case .confirm(let q): withAnimation(Motion.quick) { confirmQuestion = q }
        case .done(let s): updateRun { if $0.outcome == .running { $0.outcome = .done }; if !s.isEmpty && $0.reply == nil { $0.reply = s } }
        case .error(let s): show(reply: s); updateRun { $0.outcome = .failed; $0.reply = s }; withAnimation(Motion.quick) { status = "Something went wrong" }
        case .usage(let u, let total): sessionTokens = total; lastFirstToken = u.firstTokenSeconds; updateRun { $0.tokens = total - runTokenBase }
        case .remember(let r): if !settings.memory.contains(r) { settings.memory.append(r) }
        }
    }

    func moveCursor(_ p: CGPoint, _ g: AltitudeCore.Gesture) {
        cursor = p
        if g == .click || g == .doubleClick || g == .rightClick {
            cursorPress = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { self.cursorPress = false }
        }
    }

    func show(reply text: String) {
        log("reply(\(text))")
        withAnimation(Motion.menu) { reply = text }
        replyHide?.cancel()
        let w = DispatchWorkItem { [weak self] in withAnimation(Motion.menu) { self?.reply = nil } }
        replyHide = w
        DispatchQueue.main.asyncAfter(deadline: .now() + max(4, Double(text.count) / 15), execute: w)
    }

    // MARK: Commands

    func send(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        if confirmQuestion != nil { confirmQuestion = nil }
        if currentIndex == nil {   // first message of a new conversation
            let c = Conversation(title: String(t.prefix(60)))
            withAnimation(Motion.enter) { conversations.insert(c, at: 0) }
            currentID = c.id
            agent.switchContext(to: store.contextFile(c.id))
        }
        let i = currentIndex!
        if conversations[i].runs.last?.outcome == .running { record("You: " + t, action: false) }   // steering the current task
        else {
            runTokenBase = sessionTokens
            withAnimation(Motion.enter) { conversations[i].runs.append(Run(instruction: t)) }
            store.save(conversations[i])
        }
        unloadTTS?.cancel()
        agent.send(t)
    }

    func stop() {
        updateRun { if $0.outcome == .running { $0.outcome = .stopped } }
        agent.stop()
        finishRun()   // now, not on the agent's late working(false): the conversation may switch right after
        confirmQuestion = nil
        withAnimation(Motion.quick) { status = "Stopped"; working = false }
    }

    func confirm(_ ok: Bool) {
        withAnimation(Motion.quick) { confirmQuestion = nil }
        agent.resolveConfirm(ok)
    }

    // MARK: Conversations

    var openHome: (() -> Void)?
    func showHome() { openHome?(); NSApp.activate() }

    /// Clears the slate: the next message starts a new conversation.
    func newConversation() {
        if working { stop() }
        currentID = nil
        agent.switchContext(to: nil)
        pane = .home
    }

    func open(_ id: UUID) {
        if id != currentID {
            if working { stop() }
            currentID = id
            agent.switchContext(to: store.contextFile(id))
        }
        pane = .chat
    }

    func rename(_ id: UUID, to title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let i = conversations.firstIndex(where: { $0.id == id }) else { return }
        conversations[i].title = t
        store.save(conversations[i])
    }

    func delete(_ id: UUID) {
        if id == currentID { newConversation() }
        withAnimation(Motion.menu) { conversations.removeAll { $0.id == id } }
        store.delete(id)
    }

    func deleteAllConversations() {
        newConversation()
        for c in conversations { store.delete(c.id) }
        conversations = []
    }

    private func updateRun(_ change: (inout Run) -> Void) {
        guard let i = currentIndex, let j = conversations[i].runs.indices.last, conversations[i].runs[j].finished == nil else { return }
        change(&conversations[i].runs[j])
    }

    private func record(_ text: String, action: Bool) {
        let skip: Set<String> = ["Ready", "Listening · click to type", "Stopped", "Something went wrong"]
        guard !skip.contains(text) else { return }
        updateRun { r in
            if r.steps.last?.text != text { r.steps.append(.init(text: text, at: Date(), isAction: action)) }
        }
    }

    private func finishRun() {
        guard let i = currentIndex, conversations[i].runs.last?.finished == nil else { return }
        updateRun { r in
            r.finished = Date()
            if r.outcome == .running { r.outcome = .done }
        }
        conversations[i].updated = Date()
        store.save(conversations[i])
        if i > 0 { withAnimation(Motion.menu) { conversations.insert(conversations.remove(at: i), at: 0) } }
    }

    func clearDrawings() { withAnimation(.easeOut(duration: 0.2)) { annotations.removeAll() } }
    func remove(_ a: Annotation) { withAnimation(.easeOut(duration: 0.2)) { annotations.removeAll { $0.id == a.id } } }

    // MARK: Voice (Cmd+D toggles)

    func toggleVoice() { voiceMode ? stopListening() : startListening() }

    func startListening() {
        unloadVoice?.cancel()
        log("voice: starting (mic \(AVCaptureDevice.authorizationStatus(for: .audio).rawValue))")
        Listener.requestPermission { ok in
            Task { @MainActor in
                self.log("voice: permission \(ok)")
                guard ok else { self.show(reply: "Microphone access is off. Turn it on in System Settings > Privacy & Security > Microphone."); return }
                do {
                    if self.whisper == nil {
                        self.whisper = try Whisper(model: Whisper.modelURL(self.settings.sttModel))
                        self.log("voice: speech model loaded from \(Whisper.modelURL(self.settings.sttModel).path)")
                    }
                    let l = self.listener ?? Listener(whisper: self.whisper!)
                    l.onText = { t in Task { @MainActor in self.send(t) } }
                    l.onLevel = { v in Task { @MainActor in self.speakingLevel = v } }
                    l.onSpeaking = { s in Task { @MainActor in withAnimation(Motion.quick) { self.userSpeaking = s } } }
                    try l.start()
                    self.listener = l
                    self.log("voice: listening with \(Whisper.modelURL(self.settings.sttModel).path)")
                    withAnimation(Motion.quick) { self.voiceMode = true; self.muted = false; if !self.working { self.status = "Listening · click to type" } }
                } catch { self.show(reply: "Voice unavailable: \(error.localizedDescription)") }
            }
        }
    }

    func stopListening() {
        listener?.stop()
        withAnimation(Motion.quick) { voiceMode = false; speakingLevel = 0; userSpeaking = false; if !working { status = "Ready" } }
        // Free Whisper after 2 idle minutes.
        unloadVoice?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.listener = nil; self?.whisper = nil }
        unloadVoice = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 120, execute: w)
    }

    func toggleMute() { muted.toggle(); listener?.setMuted(muted) }

    private func scheduleTTSUnload() {
        unloadTTS?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.speaker.unload() }
        unloadTTS = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 180, execute: w)
    }

    /// Called when the overlay closes: stop listening so the mic and CPU go idle.
    func overlayClosed() {
        if voiceMode { stopListening() }
        overlayVisible = false
    }

    /// `--demo`: plays a scripted session through the real event path (screenshots, UI tests; no model or permissions needed).
    func demo() {
        let steps: [(Double, AgentEvent)] = [
            (0.3, .working(true)), (0.3, .status("Opening Keynote")),
            (1.2, .status("Adding the title slide")),
            (1.6, .annotate(Annotation(id: 9001, kind: .label, points: [CGPoint(x: 520, y: 330)], text: "Title goes here"))),
            (1.9, .annotate(Annotation(id: 9002, kind: .arrow, points: [CGPoint(x: 700, y: 380), CGPoint(x: 860, y: 520)]))),
            (2.2, .annotate(Annotation(id: 9003, kind: .circle, points: [CGPoint(x: 920, y: 560)], radius: 60))),
            (2.5, .annotate(Annotation(id: 9004, kind: .checklist, points: [CGPoint(x: 1240, y: 300)], items: ["Open Keynote", "Add title slide", "Export as PDF"]))),
            (2.8, .check(0)), (3.4, .check(1)), (3.6, .status("Exporting as PDF")),
        ]
        for (t, e) in steps { DispatchQueue.main.asyncAfter(deadline: .now() + t) { self.handle(e) } }
        for (t, p) in [(2.9, CGPoint(x: 980, y: 600)), (3.1, CGPoint(x: 1010, y: 640))] {
            DispatchQueue.main.asyncAfter(deadline: .now() + t) { self.moveCursor(p, .click) }
        }
    }

    private var hotKey: HotKey?
    /// (Re-)registers the global shortcut; returns false if another app already owns that combination.
    @discardableResult func registerHotKey() -> Bool {
        hotKey = nil   // unregisters the old one
        let hk = settings.hotkey
        hotKey = HotKey(keyCode: hk.keyCode, modifiers: hk.modifiers) { Task { @MainActor in OverlayController.shared.toggle() } }
        return hotKey != nil
    }

    func resetMemory() { settings.memory = [] }
}

extension Color {
    init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "#", with: "")
        let named: [String: String] = ["red": "ff3b30", "green": "34c759", "blue": "0a84ff", "yellow": "ffd60a", "orange": "ff9f0a",
                                       "purple": "bf5af2", "pink": "ff375f", "white": "ffffff", "black": "000000", "cyan": "64d2ff"]
        if let n = named[s.lowercased()] { s = n }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }
}
