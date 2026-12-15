import AltitudeCore
import AVFoundation
import SwiftUI

enum Pane: String, CaseIterable, Identifiable { case home = "Home", chat = "Conversation", models = "Models", voice = "Voice"
    var id: String { rawValue }
    var icon: String { switch self { case .home: "house"; case .chat: "text.bubble"; case .models: "cpu"; case .voice: "waveform" } }
    static let nav: [Pane] = [.home, .models, .voice]
}

struct HomeView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            Sidebar()
            Rectangle().fill(Palette.hairline).frame(width: 1)
            ZStack {
                Palette.page
                switch model.pane {
                case .home: HomePane()
                case .chat: ConversationView()
                case .models: SettingsPage(title: "Models") { ModelsSettings() }
                case .voice: SettingsPage(title: "Voice") { VoiceSettings() }
                }
            }
            .animation(Motion.quick, value: model.pane)
        }
        .ignoresSafeArea(.container, edges: .top)
        .tint(Palette.accent)
    }
}

// MARK: Sidebar

struct Sidebar: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openSettings) private var openSettings
    @State private var renaming: Conversation?
    @State private var newTitle = ""
    @State private var deleting: Conversation?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                AltitudeMark(size: 16)
                Text("Altitude").font(.system(size: 15, weight: .semibold))
                Spacer()
                IconButton(symbol: "square.and.pencil", label: "New conversation") { model.newConversation() }.help("New conversation (⌘N)")
            }
            .padding(.leading, 12).padding(.top, 44).padding(.bottom, 20)

            VStack(spacing: 2) {
                ForEach(Pane.nav) { p in
                    NavRow(icon: p.icon, title: p.rawValue, selected: model.pane == p) { model.pane = p }
                }
            }

            Text("Conversations").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.muted)
                .padding(.horizontal, 12).padding(.top, 24).padding(.bottom, 8)
            ScrollView {
                LazyVStack(spacing: 2) {
                    if model.conversations.isEmpty {
                        Text("Your conversations appear here").font(.system(size: 12)).foregroundStyle(Palette.muted)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12)
                    }
                    ForEach(model.conversations) { c in
                        ConversationRow(conversation: c, selected: model.pane == .chat && model.currentID == c.id,
                                        rename: { newTitle = c.title; renaming = c }, delete: { deleting = c })
                    }
                }
            }
            .scrollIndicators(.never)

            HStack(spacing: 8) {
                Button { model.pane = .models } label: {
                    HStack(spacing: 8) {
                        Circle().fill(modelReady ? Palette.positive : Palette.caution).frame(width: 6, height: 6)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(model.settings.active.name.components(separatedBy: " (").first ?? "").font(.system(size: 12, weight: .medium)).lineLimit(1)
                            Text(model.settings.active.model.isEmpty ? "default model" : model.settings.active.model)
                                .font(.system(size: 11, design: .monospaced)).foregroundStyle(Palette.muted).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Planner model")
                IconButton(symbol: "gearshape", label: "Settings") { openSettings() }.help("Settings (⌘,)")
            }
            .padding(.horizontal, 12).padding(.vertical, 12)
            .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
        }
        .padding(.horizontal, 8).padding(.bottom, 4)
        .frame(width: 240)
        .background(Palette.sidebar)
        .alert("Rename conversation", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Title", text: $newTitle)
            Button("Rename") { if let r = renaming { model.rename(r.id, to: newTitle) } }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete “\(deleting?.title ?? "")”?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete", role: .destructive) { if let d = deleting { model.delete(d.id) } }
        } message: { Text("Its tasks and what Altitude remembers of it are removed.") }
    }

    private var modelReady: Bool {
        let kind = model.settings.active.kind
        return kind == .claudeCode || kind == .codex ? CLIModel.binary(kind) != nil : true
    }
}

struct NavRow: View {
    let icon: String, title: String, selected: Bool, action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 13)).frame(width: 16).foregroundStyle(selected ? Palette.text : Palette.muted)
                Text(title).font(.system(size: 13, weight: selected ? .medium : .regular)).foregroundStyle(selected ? Palette.text : Palette.secondary)
                Spacer()
            }
            .padding(.horizontal, 12).frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Palette.raised : hover ? Palette.raised.opacity(0.5) : .clear))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(selected ? Palette.hairline : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(Motion.quick) { hover = h } }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct ConversationRow: View {
    @EnvironmentObject var model: AppModel
    let conversation: Conversation, selected: Bool, rename: () -> Void, delete: () -> Void
    @State private var hover = false
    var body: some View {
        HStack(spacing: 4) {
            if conversation.runs.last?.outcome == .running {
                Circle().fill(Palette.accent).frame(width: 6, height: 6).accessibilityLabel("Running")
            }
            Text(conversation.title).font(.system(size: 13)).lineLimit(1)
                .foregroundStyle(selected ? Palette.text : Palette.secondary)
            Spacer(minLength: 4)
            if hover || selected {
                Menu {
                    Button("Rename…", action: rename)
                    Button("Delete…", role: .destructive, action: delete)
                } label: { Image(systemName: "ellipsis").font(.system(size: 12)).foregroundStyle(Palette.muted) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().tint(Palette.muted)
                .accessibilityLabel("Conversation actions")
            }
        }
        .padding(.horizontal, 12).frame(height: 32)
        .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Palette.raised : hover ? Palette.raised.opacity(0.5) : .clear))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(selected ? Palette.hairline : .clear))
        .contentShape(Rectangle())
        .onTapGesture { model.open(conversation.id) }
        .onHover { h in withAnimation(Motion.quick) { hover = h } }
        .contextMenu {
            Button("Rename…", action: rename)
            Button("Delete…", role: .destructive, action: delete)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct IconButton: View {
    let symbol: String, label: String, action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13))
                .foregroundStyle(hover ? Palette.text : Palette.muted)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 6).fill(hover ? Palette.raised : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(Motion.quick) { hover = h } }
        .accessibilityLabel(label)
    }
}

// MARK: Composer

/// The instruction field: text, mic, and send (or stop while a task runs in this conversation).
struct Composer: View {
    @EnvironmentObject var model: AppModel
    let placeholder: String
    var showStop = false
    let submit: (String) -> Void
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            TextField("", text: $draft, prompt: Text(placeholder).foregroundStyle(Palette.muted), axis: .vertical)
                .lineLimit(1...5)
                .textFieldStyle(.plain).font(.system(size: 15)).focused($focused)
                .onSubmit(send)
                .accessibilityLabel("Instruction")
            IconButton(symbol: "mic", label: "Speak") { model.startListening(); OverlayController.shared.show() }.help("Speak (⌘D)")
            if showStop && draft.isEmpty {
                Button { model.stop() } label: { Image(systemName: "stop.fill").font(.system(size: 11)) }
                    .buttonStyle(AltButtonStyle(kind: .primary, height: 32)).help("Stop (⌘.)").accessibilityLabel("Stop")
            } else {
                Button(action: send) { Image(systemName: "arrow.up").font(.system(size: 13, weight: .semibold)) }
                    .buttonStyle(AltButtonStyle(kind: .primary, height: 32))
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel("Send")
            }
        }
        .padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 10)
        .frame(minHeight: 52)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.card))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(focused ? Palette.accent.opacity(0.6) : Palette.hairline))
        .animation(Motion.quick, value: focused)
        .onAppear { focused = true }
    }

    func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        draft = ""
        submit(text)
    }
}

// MARK: Home

struct HomePane: View {
    @EnvironmentObject var model: AppModel
    @State private var appear = false
    @State private var perms = Permissions()
    @State private var onboarding = !UserDefaults.standard.bool(forKey: "onboarded") && !CommandLine.arguments.contains("--demo")

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                header
                VStack(alignment: .leading, spacing: 12) {
                    Composer(placeholder: "Search Still for pancake recipes") { text in
                        model.newConversation()
                        model.send(text)
                        model.pane = .chat
                        OverlayController.shared.show()
                    }
                    HStack(spacing: 16) {
                        Button { OverlayController.shared.show(listen: true) } label: {
                            HStack(spacing: 8) { Text("Open Altitude"); Keycap(text: HotKey.describe(model.settings.hotkey)) }
                        }
                        .buttonStyle(AltButtonStyle(kind: .secondary))
                        Spacer()
                        HStack(spacing: 6) { Keycap(text: "Esc Esc"); Text("stop").foregroundStyle(Palette.muted) }
                        HStack(spacing: 6) { Keycap(text: "⌘D"); Text("voice").foregroundStyle(Palette.muted) }
                    }
                    .font(.system(size: 12))
                }
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 16) { recent; readiness.frame(width: 248) }
                    VStack(alignment: .leading, spacing: 24) { recent; readiness }
                }
            }
            .frame(maxWidth: 880, alignment: .leading)
            .padding(.horizontal, 32).padding(.top, 56).padding(.bottom, 32)
            .frame(maxWidth: .infinity, alignment: .leading)
            .opacity(appear ? 1 : 0).offset(y: appear ? 0 : 8)
        }
        .onAppear { perms.refresh(); withAnimation(Motion.enter) { appear = true } }
        .onReceive(NotificationCenter.default.publisher(for: .altitudePermissionGranted)) { _ in perms.refresh() }
        .sheet(isPresented: $onboarding) { Onboarding { onboarding = false; UserDefaults.standard.set(true, forKey: "onboarded"); perms.refresh() } }
    }

    var header: some View {
        HStack(alignment: .center, spacing: 20) {
            Image(nsImage: AltitudeLogo.image(size: 72)).resizable().frame(width: 72, height: 72)
                .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                Text("Tell Altitude what to do on your Mac").font(.system(size: 28, weight: .medium))
                Text("It looks at your screen, clicks and types in your apps, and tells you what it did. Move the mouse to take over.")
                    .font(.system(size: 14)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    var recent: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Recent conversations").font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.secondary)
            VStack(spacing: 0) {
                if model.conversations.isEmpty {
                    Text("Conversations you start show up here, with each step Altitude took.")
                        .font(.system(size: 13)).foregroundStyle(Palette.muted)
                        .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading).padding(.horizontal, 16)
                } else {
                    ForEach(Array(model.conversations.prefix(5).enumerated()), id: \.element.id) { i, c in
                        if i > 0 { Rectangle().fill(Palette.hairline).frame(height: 1).padding(.leading, 16) }
                        ConversationSummary(conversation: c).padding(.horizontal, 16).padding(.vertical, 12)
                            .contentShape(Rectangle()).onTapGesture { model.open(c.id) }
                    }
                }
            }
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.card))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.hairline))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    var readiness: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Access").font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.secondary)
            VStack(spacing: 4) {
                AccessRow(title: "Screen", detail: "See what's on screen", ok: perms.screen) { PermissionHelper.shared.request(.screen); perms.refresh() }
                AccessRow(title: "Control", detail: "Click and type", ok: perms.accessibility) { PermissionHelper.shared.request(.accessibility); perms.refresh() }
                AccessRow(title: "Microphone", detail: "Optional, for voice", ok: perms.mic) { Listener.requestPermission { _ in Task { @MainActor in perms.refresh() } } }
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.card))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.hairline))
        }
    }
}

struct ConversationSummary: View {
    let conversation: Conversation
    var body: some View {
        let last = conversation.runs.last
        HStack(alignment: .top, spacing: 12) {
            Circle().fill(last?.outcomeColor ?? Palette.muted).frame(width: 6, height: 6).padding(.top, 7)
            VStack(alignment: .leading, spacing: 4) {
                Text(conversation.title).font(.system(size: 14, weight: .medium)).lineLimit(1)
                Text(last?.reply ?? last?.steps.last?.text ?? "No tasks yet").font(.system(size: 13)).foregroundStyle(Palette.secondary).lineLimit(1)
            }
            Spacer(minLength: 12)
            Text("\(conversation.runs.count) \(conversation.runs.count == 1 ? "task" : "tasks") · \(conversation.updated.formatted(.relative(presentation: .named)))")
                .font(.system(size: 11, design: .monospaced)).foregroundStyle(Palette.muted).lineLimit(1).padding(.top, 3)
        }
        .accessibilityElement(children: .combine)
    }
}

struct AccessRow: View {
    let title: String, detail: String, ok: Bool, action: () -> Void
    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(ok ? Palette.positive : Palette.caution).frame(width: 6, height: 6)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.system(size: 13, weight: .medium))
                Text(detail).font(.system(size: 12)).foregroundStyle(Palette.muted)
            }
            Spacer()
            if ok { Text("On").font(.system(size: 12)).foregroundStyle(Palette.muted) }
            else { Button("Allow", action: action).buttonStyle(AltButtonStyle(kind: .secondary, height: 24)) }
        }
        .padding(.horizontal, 8).frame(height: 44)
        .accessibilityElement(children: .combine)
        .accessibilityValue(ok ? "Granted" : "Not granted")
    }
}

struct Permissions {
    var screen = false, accessibility = false, mic = false
    mutating func refresh() {
        screen = Screen.hasPermission
        accessibility = InputDriver.isTrusted
        mic = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    }
}

// MARK: Conversation

extension Run {
    var outcomeColor: Color {
        switch outcome { case .running: Palette.accent; case .done: Palette.positive; case .stopped: Palette.muted; case .failed: Palette.negative }
    }
    var outcomeText: String {
        switch outcome { case .running: "Running"; case .done: "Done"; case .stopped: "Stopped"; case .failed: "Failed" }
    }
    var meta: String {
        let s = Int(seconds.rounded())
        let time = s < 60 ? "\(s) s" : "\(s / 60) min \(s % 60) s"
        return [outcomeText, time, tokens > 0 ? "\(tokens.formatted()) tokens" : nil, started.formatted(date: .omitted, time: .shortened)]
            .compactMap { $0 }.joined(separator: " · ")
    }
}

/// The steps of one run on an altimeter tape: a vertical rule with a tick per step, and a longer tick for the result.
struct StepTape: View {
    let run: Run
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(run.steps.enumerated()), id: \.offset) { _, step in
                row(tick: 8, color: Palette.muted) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(step.text)
                            .font(step.isAction ? .system(size: 12, design: .monospaced) : .system(size: 13))
                            .foregroundStyle(step.isAction ? Palette.secondary : Palette.text)
                        Spacer(minLength: 8)
                        Text(String(format: "+%.1f s", step.at.timeIntervalSince(run.started)))
                            .font(.system(size: 11, design: .monospaced)).foregroundStyle(Palette.muted).monospacedDigit()
                    }
                }
            }
            if let reply = run.reply, run.finished != nil {
                row(tick: 14, color: run.outcomeColor) {
                    Text(reply).font(.system(size: 14)).foregroundStyle(Palette.text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .background(alignment: .leading) { Rectangle().fill(Palette.hairline).frame(width: 1) }
    }

    private func row<C: View>(tick: CGFloat, color: Color, @ViewBuilder content: () -> C) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Rectangle().fill(color).frame(width: tick, height: 1.5).frame(width: 16, alignment: .leading).padding(.top, 8)
            content()
        }
        .padding(.vertical, 4)
    }
}

/// One exchange: your instruction on the right, Altitude's steps and answer below it.
struct RunThread: View {
    let run: Run
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Spacer(minLength: 96)
                Text(run.instruction).font(.system(size: 14)).textSelection(.enabled)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.raised))
            }
            HStack(spacing: 8) {
                AltitudeMark(size: 14, color: Palette.secondary)
                Text(run.meta).font(.system(size: 11, design: .monospaced)).foregroundStyle(Palette.muted).monospacedDigit()
            }
            StepTape(run: run).padding(.leading, 6)
        }
    }
}

struct ConversationView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        if let c = model.current {
            VStack(spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(c.title).font(.system(size: 20, weight: .medium)).lineLimit(1)
                    Spacer()
                    Text("\(c.runs.count) \(c.runs.count == 1 ? "task" : "tasks") · \(c.tokens.formatted()) tokens · started \(c.created.formatted(date: .abbreviated, time: .omitted))")
                        .font(.system(size: 11, design: .monospaced)).foregroundStyle(Palette.muted).monospacedDigit()
                }
                .padding(.horizontal, 32).padding(.top, 48).padding(.bottom, 16)
                Rectangle().fill(Palette.hairline).frame(height: 1)
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 32) {
                            ForEach(c.runs) { RunThread(run: $0) }
                            Color.clear.frame(height: 1).id("end")
                        }
                        .frame(maxWidth: 760, alignment: .leading)
                        .padding(.horizontal, 32).padding(.vertical, 24)
                        .frame(maxWidth: .infinity)
                    }
                    .onAppear { proxy.scrollTo("end", anchor: .bottom) }
                    .onChange(of: c.runs.count) { _, _ in withAnimation(Motion.enter) { proxy.scrollTo("end", anchor: .bottom) } }
                    .onChange(of: c.runs.last?.steps.count) { _, _ in withAnimation(Motion.enter) { proxy.scrollTo("end", anchor: .bottom) } }
                }
                Composer(placeholder: "Follow up", showStop: model.working) { text in
                    model.send(text)
                    OverlayController.shared.show()
                }
                .frame(maxWidth: 760)
                .padding(.horizontal, 32).padding(.bottom, 24).padding(.top, 8)
                .id(c.id)   // fresh draft per conversation
            }
        } else {
            HomePane()
        }
    }
}

/// Models and Voice inside the main window: a page title over the native grouped form.
struct SettingsPage<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 28, weight: .medium)).padding(.horizontal, 32).padding(.top, 56)
            content.scrollContentBackground(.hidden).frame(maxWidth: 720, alignment: .leading).padding(.horizontal, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: Onboarding

/// First run: the three permissions and the shortcut, each optional except Screen + Control for acting.
struct Onboarding: View {
    let done: () -> Void
    @State private var perms = Permissions()
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()   // only while this sheet is open

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(spacing: 16) {
                Image(nsImage: AltitudeLogo.image(size: 56)).resizable().frame(width: 56, height: 56).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Set up Altitude").font(.system(size: 20, weight: .medium))
                    Text("It needs to see your screen and use your mouse and keyboard. Screen images and audio are never stored.")
                        .font(.system(size: 13)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            VStack(spacing: 4) {
                AccessRow(title: "Screen Recording", detail: "See what's on screen", ok: perms.screen) { PermissionHelper.shared.request(.screen) }
                AccessRow(title: "Accessibility", detail: "Click and type for you", ok: perms.accessibility) { PermissionHelper.shared.request(.accessibility) }
                AccessRow(title: "Microphone", detail: "Optional, to talk to Altitude", ok: perms.mic) { Listener.requestPermission { _ in } }
                HStack(spacing: 8) {
                    Color.clear.frame(width: 6, height: 6)
                    Text("Shortcut").font(.system(size: 13, weight: .medium))
                    Spacer()
                    ShortcutRecorder()
                }
                .padding(.horizontal, 8).frame(height: 44)
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.card))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.hairline))
            HStack {
                Spacer()
                Button("Get started", action: done).buttonStyle(AltButtonStyle(kind: .primary, height: 36)).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 440)
        .background(Palette.page)
        .onAppear { perms.refresh() }
        .onReceive(tick) { _ in perms.refresh() }
    }
}
