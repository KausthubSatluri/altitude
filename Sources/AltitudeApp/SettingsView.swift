import AltitudeCore
import Carbon.HIToolbox
import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings().tabItem { Label("General", systemImage: "gearshape") }
            ModelsSettings().tabItem { Label("Models", systemImage: "cpu") }
            VoiceSettings().tabItem { Label("Voice", systemImage: "waveform") }
        }
        .frame(width: 560, height: 480)
        .tint(Palette.accent)
    }
}

struct GeneralSettings: View {
    @EnvironmentObject var model: AppModel
    @State private var editing = false
    var body: some View {
        Form {
            Section("Altitude") {
                LabeledContent("Open Altitude") { ShortcutRecorder() }
                LabeledContent("Custom instructions") {
                    Button("Edit…") { editing = true }
                }
                Picker("Model speed", selection: $model.settings.modelSpeed) {
                    Text("Default").tag(ModelSpeed.default); Text("Fastest").tag(ModelSpeed.fastest)
                }
                Text("Applies next time you stop Altitude. Fastest uses the fast provider and shorter replies.").font(.caption).foregroundStyle(.secondary)
                Picker("Mouse speed", selection: $model.settings.actionSpeed) {
                    Text("Deliberate").tag(ActionSpeed.deliberate); Text("Balanced").tag(ActionSpeed.balanced); Text("Fast").tag(ActionSpeed.fast)
                }
                Toggle("Listen when Altitude opens (click it to type instead)", isOn: $model.settings.autoListen)
                Toggle("Keep focus in Altitude (type while it controls your apps)", isOn: $model.settings.keepFocus)
            }
            Section {
                Toggle("Remember preferences you mention", isOn: $model.settings.useMemory)
                if model.settings.memory.isEmpty {
                    Text("Nothing yet. When you say something like “use Apple Mail for email”, Altitude keeps it here.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ForEach(Array(model.settings.memory.enumerated()), id: \.offset) { i, m in
                    HStack {
                        Text(m).textSelection(.enabled)
                        Spacer()
                        Button { model.settings.memory.remove(at: i) } label: { Image(systemName: "xmark") }
                            .buttonStyle(.borderless).foregroundStyle(.secondary).help("Forget this").accessibilityLabel("Forget \(m)")
                    }
                }
                if !model.settings.memory.isEmpty {
                    Button("Forget all", role: .destructive) { model.resetMemory() }
                }
            } header: { Text("Remembered preferences") }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $editing) { InstructionsEditor(text: $model.settings.customInstructions, done: { editing = false }) }
    }
}

struct InstructionsEditor: View {
    @Binding var text: String
    let done: () -> Void
    @State private var draft = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Custom instructions").font(.headline)
            Text("Tell Altitude how you like to work, e.g. “Use Apple Mail for email.”").font(.caption).foregroundStyle(.secondary)
            TextEditor(text: $draft).font(.body).frame(height: 160).scrollContentBackground(.hidden)
                .padding(6).background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
            HStack { Spacer(); Button("Cancel", action: done); Button("Save") { text = draft; done() }.buttonStyle(.borderedProminent) }
        }
        .padding(20).frame(width: 440)
        .onAppear { draft = text }
    }
}

struct ModelsSettings: View {
    @EnvironmentObject var model: AppModel
    @State private var key = ""
    @State private var available: [String] = []
    @State private var test = ""

    var index: Int { model.settings.providers.firstIndex { $0.id == model.settings.activeProvider } ?? 0 }

    var body: some View {
        Form {
            Section("Planner model") {
                Picker("Provider", selection: $model.settings.activeProvider) {
                    ForEach(model.settings.providers) { p in Text(p.name).tag(p.id) }
                }
                .onChange(of: model.settings.activeProvider) { _, _ in key = ""; available = []; test = ""; model.rebuildAgent() }
                if [.claudeCode, .codex].contains(model.settings.active.kind) {
                    let kind = model.settings.active.kind
                    TextField("Model", text: $model.settings.providers[index].model, prompt: Text(kind == .claudeCode ? "haiku, sonnet or opus" : "default"))
                    if let bin = CLIModel.binary(kind) {
                        Text("Uses your signed-in \(kind == .claudeCode ? "Claude" : "ChatGPT") plan through \((bin as NSString).abbreviatingWithTildeInPath). No API key needed; its tools are turned off.")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text(CLIModel.installHint(kind)).font(.caption).foregroundStyle(.orange).textSelection(.enabled)
                    }
                    HStack { Button("Test") { Task { await runTest() } }; Text(test).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                } else {
                    TextField("Model", text: $model.settings.providers[index].model)
                    if !available.isEmpty {
                        Picker("Available", selection: $model.settings.providers[index].model) { ForEach(available, id: \.self) { Text($0).tag($0) } }
                    }
                    TextField("Base URL", text: $model.settings.providers[index].baseURL)
                    SecureField(model.settings.providers[index].apiKey == nil ? "API key (stored in Keychain)" : "API key ••••••• (stored)", text: $key)
                        .onSubmit { Keychain.set(model.settings.activeProvider, key); key = "" }
                    Toggle("Send screenshots (vision model)", isOn: $model.settings.providers[index].vision)
                    HStack {
                        Button("Save key") { Keychain.set(model.settings.activeProvider, key); key = "" }.disabled(key.isEmpty)
                        Button("List models") { Task { available = (try? await ChatClient(model.settings.active).listModels()) ?? []; test = available.isEmpty ? "No models listed" : "" } }
                        Button("Test") { Task { await runTest() } }
                        Text(test).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
            }
            Section("Fastest mode") {
                Picker("Fast provider", selection: Binding(get: { model.settings.fastProvider ?? "" }, set: { model.settings.fastProvider = $0.isEmpty ? nil : $0 })) {
                    Text("Same as planner").tag("")
                    ForEach(model.settings.providers) { p in Text(p.name).tag(p.id) }
                }
            }
            Section("Token budget") {
                Stepper("Screenshot width: \(model.settings.screenshotWidth) px", value: $model.settings.screenshotWidth, in: 512...1600, step: 128)
                Stepper("Recent steps kept verbatim: \(model.settings.historyTurns)", value: $model.settings.historyTurns, in: 1...12)
                Stepper("Context budget: \(model.settings.contextBudgetTokens) tokens", value: $model.settings.contextBudgetTokens, in: 2000...32000, step: 1000)
            }
        }
        .formStyle(.grouped)
    }

    func runTest() async {
        test = "Testing…"
        var c = ChatClient(model.settings.active); c.maxTokens = 16
        do {
            let (text, u) = try await c.stream([ChatMessage(.system, "Reply with one word."), ChatMessage(.user, "Say ready.")]) { _ in }
            test = "“\(text.prefix(20))” · first token \(Int((u.firstTokenSeconds ?? 0) * 1000)) ms"
        } catch { test = error.localizedDescription }
    }
}

struct VoiceSettings: View {
    @EnvironmentObject var model: AppModel
    @State private var downloading = false
    @State private var downloadError = ""
    @State private var voiceInstalled = Kokoro.installed

    func download() {
        downloading = true; downloadError = ""
        Task {
            do { try await Kokoro.download(); voiceInstalled = true; model.settings.ttsEnabled = true }
            catch { downloadError = error.localizedDescription }
            downloading = false
        }
    }
    var body: some View {
        Form {
            Section("Speech to text (local Whisper, English)") {
                Picker("Model", selection: $model.settings.sttModel) {
                    Text("base.en q5_1 (57 MB, fastest)").tag("ggml-base.en-q5_1.bin")
                    Text("small.en q5_1 (190 MB, more accurate)").tag("ggml-small.en-q5_1.bin")
                }
                Text("Each pause in your speech is transcribed and sent at once, so Altitude starts before you finish.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Spoken replies (local Kokoro)") {
                Toggle("Speak replies aloud", isOn: $model.settings.ttsEnabled)
                if voiceInstalled {
                    Stepper("Voice: \(model.settings.ttsVoice)", value: $model.settings.ttsVoice, in: 0...10)
                    Slider(value: $model.settings.ttsSpeed, in: 0.8...1.6) { Text("Speed") }
                    Button("Preview") { model.speaker.say("I found three flights under four hundred dollars.") }
                } else {
                    HStack {
                        Button(downloading ? "Downloading…" : "Download voice (150 MB)") { download() }.disabled(downloading)
                        Text(downloadError).font(.caption).foregroundStyle(.red).lineLimit(2)
                    }
                    Text("Runs on this Mac. Nothing you hear is sent anywhere.").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }
}


/// Click, then press a key combination with at least one of ⌃ ⌥ ⌘. Esc cancels.
struct ShortcutRecorder: View {
    @EnvironmentObject var model: AppModel
    @State private var recording = false
    @State private var monitor: Any?
    @State private var error = ""

    var body: some View {
        HStack(spacing: 8) {
            if !error.isEmpty { Text(error).font(.caption).foregroundStyle(.red) }
            Button(recording ? "Press shortcut…" : HotKey.describe(model.settings.hotkey)) { recording ? stop() : start() }
                .font(.system(.body, design: .rounded))
                .accessibilityLabel("Change shortcut")
        }
        .onDisappear(perform: stop)
    }

    func start() {
        error = ""; recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            if e.keyCode == 53 { stop(); return nil }
            let mods = HotKey.carbonModifiers(e.modifierFlags)
            guard mods & UInt32(controlKey | optionKey | cmdKey) != 0 else { error = "Add ⌃, ⌥ or ⌘"; return nil }
            let old = model.settings.hotkey
            model.settings.hotkey = Hotkey(keyCode: UInt32(e.keyCode), modifiers: mods)
            if !model.registerHotKey() { error = "Taken by another app"; model.settings.hotkey = old; model.registerHotKey() }
            stop(); return nil
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil; recording = false
    }
}
