import AVFoundation
import CoreGraphics
// Assert-based tests (Command Line Tools ship no XCTest). Run: swift run altitude-tests
import Foundation
import AltitudeCore

// `altitude-tests bench`: startup, capture, STT, TTS and first-token numbers (written to bench.json).
if CommandLine.arguments.dropFirst().first == "bench" {
    await Bench.run(settings: Settings.load())
    exit(0)
}

// `altitude-tests cli <n>`: n back-to-back calls to the active CLI provider, timed (a step that never returns shows here).
if CommandLine.arguments.dropFirst().first == "cli" {
    let n = Int(CommandLine.arguments.dropFirst(2).first ?? "") ?? 10
    let client = ChatClient(Settings.load().active)
    for i in 1...n {
        let t0 = Date()
        let (r, _) = try await client.stream([ChatMessage(.system, "Reply with JSON only."), ChatMessage(.user, "Reply {\"n\":\(i)}")]) { _ in }
        print(String(format: "%2d %.2f s %@", i, Date().timeIntervalSince(t0), r.trimmingCharacters(in: .whitespacesAndNewlines)))
    }
    exit(0)
}

// `altitude-tests voices <dir>`: enroll from enroll*.wav, then how close every other clip (and 1.5 s pieces) is to that voice.
if CommandLine.arguments.dropFirst().first == "voices", CommandLine.arguments.count >= 3 {
    let dir = URL(fileURLWithPath: CommandLine.arguments[2])
    func load(_ u: URL) -> [Float] {
        guard let f = try? AVAudioFile(forReading: u, commonFormat: .pcmFormatFloat32, interleaved: false),
              let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)), (try? f.read(into: b)) != nil,
              let ch = b.floatChannelData?[0] else { return [] }
        return Array(UnsafeBufferPointer(start: ch, count: Int(b.frameLength)))
    }
    let vp = try VoicePrint()
    let files = (try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)).filter { $0.pathExtension == "wav" }.sorted { $0.path < $1.path }
    let t0 = Date()
    let prof = VoicePrint.profile(from: files.filter { $0.lastPathComponent.hasPrefix("enroll") }.compactMap { vp.embed(load($0)) })!
    print(String(format: "enrolled in %.2fs, dim %d, threshold %.2f", Date().timeIntervalSince(t0), vp.dim, VoicePrint.threshold))
    var clips: [(String, [Float])] = files.filter { !$0.lastPathComponent.hasPrefix("enroll") }.map { ($0.deletingPathExtension().lastPathComponent, load($0)) }
    if let me = clips.first(where: { $0.0 == "me_a" })?.1, let bg = clips.first(where: { $0.0 == "other_daniel" })?.1 {
        let n = min(me.count, bg.count)
        clips.append(("me_a + daniel at half volume", (0..<n).map { me[$0] + 0.5 * bg[$0] }))
        clips.append(("daniel + me_a at a quarter", (0..<n).map { bg[$0] + 0.25 * me[$0] }))
    }
    for (name, x) in clips {
        let t = Date()
        let whole = vp.embed(x).map { VoicePrint.similarity($0, prof) } ?? -1
        let ms = Date().timeIntervalSince(t) * 1000
        let pieces = stride(from: 0, to: max(0, x.count - 24000 + 1), by: 24000).compactMap { vp.embed(Array(x[$0..<($0 + 24000)])).map { VoicePrint.similarity($0, prof) } }
        print(String(format: "%-30@ whole %.2f (%@) %.0f ms | 1.5 s pieces: %@", name as NSString, whole, whole >= VoicePrint.threshold ? "YOU" : "ignored", ms,
                     pieces.map { String(format: "%.2f", $0) }.joined(separator: " ")))
    }
    exit(0)
}

// `altitude-tests say <out.wav> <voice> <text>`: Kokoro to a WAV file (demo-video voice-overs).
if CommandLine.arguments.dropFirst().first == "say", CommandLine.arguments.count >= 5 {
    let a = CommandLine.arguments
    let k = try Kokoro()
    let samples = k.synthesize(a[4...].joined(separator: " "), voice: Int32(a[3]) ?? 0, speed: 1.0)
    try writeWAV(samples, rate: k.sampleRate, to: a[2])
    exit(samples.isEmpty ? 1 : 0)
}

// `altitude-tests draft <model file> <wav>`: live-transcript drafts of a recording, as they'd appear while you talk.
func drafts() throws {
    let a = CommandLine.arguments
    let w = try Whisper(model: Whisper.modelURL(a[2]))
    let f = try AVAudioFile(forReading: URL(fileURLWithPath: a[3]))
    let buf = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length))!
    try f.read(into: buf)
    let s = Bench.resample(Array(UnsafeBufferPointer(start: buf.floatChannelData![0], count: Int(buf.frameLength))), from: Int(f.processingFormat.sampleRate))
    for n in stride(from: 11200, through: s.count, by: 11200) {
        let t0 = Date(); let text = w.transcribe(Array(s.prefix(n)), draft: true)
        print(String(format: "%.1fs %4.0fms  ", Double(n) / 16000, Date().timeIntervalSince(t0) * 1000) + text)
    }
    let t0 = Date(); let final = w.transcribe(s)
    print(String(format: "final (%.0f ms): ", Date().timeIntervalSince(t0) * 1000) + final)
}
if CommandLine.arguments.dropFirst().first == "draft", CommandLine.arguments.count >= 4 { try drafts(); exit(0) }   // Whisper is freed before exit

// `altitude-tests hear <model file> <clip.wav | pause:seconds>...`: replays clips and pauses through the real Listener in
// real time (as the microphone would deliver them) and prints each draft and each finished turn.
func readWAV(_ path: String) throws -> [Float] {
    let f = try AVAudioFile(forReading: URL(fileURLWithPath: path))
    let buf = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length))!
    try f.read(into: buf)
    return Bench.resample(Array(UnsafeBufferPointer(start: buf.floatChannelData![0], count: Int(buf.frameLength))), from: Int(f.processingFormat.sampleRate))
}
func hear() throws {
    let a = CommandLine.arguments
    let l = Listener(whisper: try Whisper(model: Whisper.modelURL(a[2])))
    // ALTITUDE_PARAKEET=1: transcribe with Parakeet (the app's default engine).
    if ProcessInfo.processInfo.environment["ALTITUDE_PARAKEET"] == "1" {
        let t0 = Date()
        l.parakeet = try Parakeet()
        print(String(format: "(Parakeet loaded in %.2f s)", Date().timeIntervalSince(t0)))
    }
    // ALTITUDE_LIVE=1: use Apple's live on-device recognizer.
    if ProcessInfo.processInfo.environment["ALTITUDE_LIVE"] == "1" {
        final class Box: @unchecked Sendable { var t: LiveTranscriber? }
        let box = Box(), ready = DispatchSemaphore(value: 0)
        Task { box.t = await AppleSpeech.make(); ready.signal() }
        ready.wait()
        l.live = box.t
        print(box.t == nil ? "(Apple live speech unavailable: Whisper only)" : "(Apple live speech on; Whisper is the fallback)")
    }
    // ALTITUDE_VOICEPRINT=<dir>: only your voice, enrolled from <dir>/enroll*.wav.
    if let dir = ProcessInfo.processInfo.environment["ALTITUDE_VOICEPRINT"] {
        let vp = try VoicePrint()
        let files = try FileManager.default.contentsOfDirectory(atPath: dir).filter { $0.hasPrefix("enroll") }.sorted()
        l.voice = vp
        l.profile = VoicePrint.profile(from: try files.compactMap { vp.embed(try readWAV(dir + "/" + $0)) })
        l.onIgnored = { sim in print(String(format: "  [ignored: not your voice, match %.2f]", sim)) }
        print("(only your voice: enrolled from \(files.count) clips)")
    }
    var audio: [Float] = []
    for item in a[3...] {
        if item.hasPrefix("pause:") { audio += [Float](repeating: 0, count: Int((Double(item.dropFirst(6)) ?? 1) * 16000)) }
        else { audio += try readWAV(item) }
    }
    print(String(format: "(speech ends at %.1fs of audio)", Double(audio.count) / 16000))
    audio += [Float](repeating: 0, count: 16000 * 4)
    let t0 = Date()
    final class Fed: @unchecked Sendable { var samples = 0 }
    let fed = Fed()
    let stamp = { String(format: "%5.1fs (audio %4.1fs) ", Date().timeIntervalSince(t0), Double(fed.samples) / 16000) }
    l.onPartial = { print(stamp() + "draft: " + $0) }
    l.onText = { print(stamp() + "TURN: " + $0) }
    for start in stride(from: 0, to: audio.count, by: 1600) {
        l.feed(Array(audio[start..<min(start + 1600, audio.count)]))
        fed.samples = min(start + 1600, audio.count)
        Thread.sleep(until: t0 + Double(fed.samples) / 16000)   // real time, without drift
    }
    Thread.sleep(forTimeInterval: 3)
}
if CommandLine.arguments.dropFirst().first == "hear", CommandLine.arguments.count >= 4 { try hear(); exit(0) }

/// 16-bit mono PCM WAV.
func writeWAV(_ s: [Float], rate: Int, to path: String) throws {
    var d = Data()
    func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
    func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
    d.append(contentsOf: Array("RIFF".utf8)); u32(UInt32(36 + s.count * 2)); d.append(contentsOf: Array("WAVEfmt ".utf8))
    u32(16); u16(1); u16(1); u32(UInt32(rate)); u32(UInt32(rate * 2)); u16(2); u16(16)
    d.append(contentsOf: Array("data".utf8)); u32(UInt32(s.count * 2))
    for x in s { u16(UInt16(bitPattern: Int16(max(-1, min(1, x)) * 32767))) }
    try d.write(to: URL(fileURLWithPath: path))
}

/// `altitude-tests echo <dir> <out.wav> [voice.wav at-seconds level]...`: remove the Mac's own sound from a recording made
/// with `--echo-record`, with voices mixed into the mic at a level (RMS). Writes the mix and the cleaned result.
func echoTest() throws {
    let a = CommandLine.arguments, dir = a[2]
    func load(_ k: String) throws -> [([Float], Double)] {
        let d = try Data(contentsOf: URL(fileURLWithPath: "\(dir)/\(k).f32"))
        let all = d.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        var i = 0
        return try String(contentsOfFile: "\(dir)/\(k).txt", encoding: .utf8).split(separator: "\n").map { line in
            let f = line.split(separator: " "), n = Int(f[1])!
            defer { i += n }
            return (Array(all[i..<(i + n)]), Double(f[0])!)
        }
    }
    var mic = try load("mic"); let ref = try load("ref")
    var flat = mic.flatMap { $0.0 }
    for k in stride(from: 4, to: a.count - 2, by: 3) {
        let v = try readWAV(a[k]), at = Int(Double(a[k + 1])! * 16000), level = Float(a[k + 2])!
        let g = level / sqrt(v.reduce(0) { $0 + $1 * $1 } / Float(v.count))
        for (i, x) in v.enumerated() where at + i < flat.count { flat[at + i] += x * g }
    }
    var i = 0
    for k in mic.indices { let n = mic[k].0.count; mic[k].0 = Array(flat[i..<(i + n)]); i += n }
    let er = EchoRemover(); var out: [Float] = [], r = 0
    let t0 = Date()
    for (s, t) in mic {
        while r < ref.count, ref[r].1 <= t + 0.1 { er.playing(ref[r].0, at: ref[r].1); r += 1 }
        out += er.clean(s, at: t)
    }
    print(String(format: "cleaned %.1fs in %.2fs", Double(flat.count) / 16000, Date().timeIntervalSince(t0)))
    func rms(_ x: ArraySlice<Float>) -> Float { sqrt(x.reduce(0) { $0 + $1 * $1 } / Float(max(1, x.count))) }
    for sec in 0..<(out.count / 16000) { print(String(format: "%2d  mic %.4f  cleaned %.4f", sec, rms(flat[(sec * 16000)..<((sec + 1) * 16000)]), rms(out[(sec * 16000)..<((sec + 1) * 16000)]))) }
    try writeWAV(flat, rate: 16000, to: a[3].replacingOccurrences(of: ".wav", with: "-raw.wav"))
    try writeWAV(out, rate: 16000, to: a[3])
}

/// `altitude-tests scene <mic.wav> <ref.wav> <enroll dir>`: the whole path, faster than real time: the Mac plays ref while the
/// mic hears mic; prints each judged turn. ref "-": nothing playing.
func sceneTest() throws {
    let a = CommandLine.arguments, vp = try VoicePrint()
    VoicePrint.threshold = 0.46
    let l = Listener(whisper: try Whisper(model: URL(fileURLWithPath: ProcessInfo.processInfo.environment["ALTITUDE_WHISPER"]!)))
    l.parakeet = try Parakeet(); l.voice = vp
    l.profile = VoicePrint.profile(from: try FileManager.default.contentsOfDirectory(atPath: a[4]).filter { $0.hasPrefix("enroll") }.sorted().compactMap { vp.embed(VoicePrint.voiced(try readWAV(a[4] + "/" + $0))) })
    l.onJudged = { print(String(format: "  match %.2f", $0) + ($1.map { String(format: " share %.2f", $0) } ?? "")) }
    l.onIgnored = { print(String(format: "  ignored %.2f", $0)) }
    l.onText = { print("  TURN: " + $0) }
    let mic = try readWAV(a[2]), ref = a[3] == "-" ? [] : try readWAV(a[3])
    if !ref.isEmpty { l.removeEcho(true) }
    for i in stride(from: 0, to: mic.count - 1600, by: 1600) {
        let t = 50 + Double(i) / 16000
        if i + 1600 <= ref.count { l.playing(Array(ref[i..<(i + 1600)]), at: t) }
        l.feed(Array(mic[i..<(i + 1600)]), at: t)
        l.drain(); Thread.sleep(forTimeInterval: 0.02)   // room for drafts
    }
    Thread.sleep(forTimeInterval: 0.5)
}
if CommandLine.arguments.dropFirst().first == "scene", CommandLine.arguments.count >= 5 { try sceneTest(); exit(0) }
if CommandLine.arguments.dropFirst().first == "echo", CommandLine.arguments.count >= 4 { try echoTest(); exit(0) }

var failures = 0, passed = 0
func check(_ cond: @autoclosure () -> Bool, _ name: String, file: String = #file, line: Int = #line) {
    if cond() { passed += 1 } else { failures += 1; print("FAIL \(name) (\(file.split(separator: "/").last!):\(line))") }
}

// Streaming parser: actions come out as soon as each object closes, across arbitrary chunk boundaries.
do {
    let reply = #"{"status":"Opening Safari","actions":[{"open":"Safari"},{"click":[10,20]},{"type":"a {tricky} \"str]ing\""}],"note":"x","done":false}"#
    var p = StreamingActionParser()
    var got: [[String: Any]] = []
    var sawStatusEarly = false
    for (i, ch) in reply.enumerated() {
        got += p.feed(String(ch))
        if i == 40 { sawStatusEarly = p.status == "Opening Safari" }
    }
    check(got.count == 3, "parser finds 3 actions")
    check(got.first?["open"] as? String == "Safari", "first action is open")
    check((got[1]["click"] as? [Int]) == [10, 20], "click coords")
    check(got.last?["type"] as? String == "a {tricky} \"str]ing\"", "braces/brackets/escapes inside strings")
    check(sawStatusEarly, "status is available before the reply finishes")
    let parsed = StreamingActionParser.parseReply("Sure!\n```json\n" + reply + "\n```")
    check(parsed?["done"] as? Bool == false, "lenient parse with fences and prose")
    var none = StreamingActionParser()
    check(none.feed(#"{"say":"hi","done":true}"#).isEmpty, "no actions key -> no actions")
    check(none.say == "hi", "say is available as soon as its string closes")
    var half = StreamingActionParser(); _ = half.feed(#"{"say":"Yes, I can he"#)
    check(half.say == nil, "a half-written say is not shown")
}

// Context window: old turns fold into a bounded summary; the newest screenshot is the only image.
do {
    var c = ContextWindow(keepTurns: 2, budgetTokens: 100_000)
    for i in 1...6 { c.append(user: "step \(i)", reply: #"{"done":false}"#, note: "did \(i)") }
    check(c.turns.count == 2, "keeps last 2 turns")
    check(c.summary.contains("did 1") && c.summary.contains("did 4") && !c.summary.contains("did 5"), "summary holds folded notes")
    let m = c.messages(system: "sys", current: "now", jpeg: Data([1, 2, 3]))
    check(m.filter { $0.jpeg != nil }.count == 1 && m.last?.jpeg != nil, "only newest message carries an image")
    var tight = ContextWindow(keepTurns: 50, budgetTokens: 60)
    for i in 1...20 { tight.append(user: String(repeating: "word ", count: 30) + "\(i)", reply: "{}", note: "n\(i)") }
    check(tight.turns.count <= 2, "token budget forces compaction (\(tight.turns.count) turns)")
    var long = ContextWindow(keepTurns: 1, budgetTokens: 100_000)
    for i in 1...500 { long.append(user: "u", reply: "{}", note: "note number \(i) with some words") }
    check(long.summary.count <= 900, "summary stays bounded")
}

// Key combos.
do {
    let cmdS = InputDriver.parseCombo("cmd+s")
    check(cmdS?.0 == 1 && cmdS?.1.contains(.maskCommand) == true, "cmd+s")
    check(InputDriver.parseCombo("return")?.0 == 36, "return")
    check(InputDriver.parseCombo("cmd+shift+t")?.1.contains(.maskShift) == true, "cmd+shift+t")
    check(InputDriver.parseCombo("cmd+-")?.0 == 27, "cmd+minus")
    check(InputDriver.parseCombo("nonsense") == nil, "unknown key -> nil")
}

// Frame coordinate mapping (model pixels -> screen points).
do {
    let f = Frame(jpeg: Data(), pixelSize: CGSize(width: 1024, height: 576), screenSize: CGSize(width: 1920, height: 1080), hash: 0, capturedAt: Date())
    let p = f.toScreen(512, 288)
    check(abs(p.x - 960) < 0.01 && abs(p.y - 540) < 0.01, "center maps to center")
    let side = Frame(jpeg: Data(), pixelSize: CGSize(width: 1024, height: 576), screenSize: CGSize(width: 1920, height: 1080), hash: 0, capturedAt: Date(), origin: CGPoint(x: 1920, y: -200))
    check(side.toScreen(0, 0) == CGPoint(x: 1920, y: -200), "second display: model pixels map into that display")
}

// Provider stream parsing for all three API shapes.
do {
    var u = Usage()
    let oa: [String: Any] = ["choices": [["delta": ["content": "Hi"]]]]
    let an: [String: Any] = ["type": "content_block_delta", "delta": ["type": "text_delta", "text": "Yo"]]
    let ge: [String: Any] = ["candidates": [["content": ["parts": [["text": "Hey"]]]]], "usageMetadata": ["promptTokenCount": 7]]
    check(ChatClient.parseDelta(oa, kind: .openai, usage: &u) == "Hi", "openai delta")
    check(ChatClient.parseDelta(an, kind: .anthropic, usage: &u) == "Yo", "anthropic delta")
    check(ChatClient.parseDelta(ge, kind: .gemini, usage: &u) == "Hey" && u.input == 7, "gemini delta + usage")
}

// Request building: Anthropic marks the system prefix cacheable; images only where enabled.
do {
    let msgs = [ChatMessage(.system, "S"), ChatMessage(.user, "U", jpeg: Data([0xFF, 0xD8]))]
    let an = try ChatClient(ProviderConfig(id: "a", name: "a", kind: .anthropic, baseURL: "https://x/v1", model: "m")).body(msgs)
    check(an.contains("cache_control") && an.contains("image/jpeg"), "anthropic cache_control + image")
    let blind = try ChatClient(ProviderConfig(id: "o", name: "o", kind: .openai, baseURL: "http://x/v1", model: "m", vision: false)).body(msgs)
    check(!blind.contains("image_url"), "vision=false sends no image")
    let ge = try ChatClient(ProviderConfig(id: "g", name: "g", kind: .gemini, baseURL: "https://x/v1beta", model: "m")).body(msgs)
    check(ge.contains("systemInstruction") && ge.contains("inline_data"), "gemini body")
} catch { check(false, "request building threw \(error)") }

// Settings round trip with missing keys.
do {
    let s = try JSONDecoder().decode(Settings.self, from: Data(#"{"activeProvider":"openai","ttsSpeed":1.3}"#.utf8))
    check(s.activeProvider == "openai" && s.ttsSpeed == 1.3 && s.maxSteps == 200 && s.speakReplies && s.sttModel == "", "partial config decodes with defaults")
    let old = try JSONDecoder().decode(Settings.self, from: Data(#"{"memory":["use Mail"],"ttsEnabled":false,"maxSteps":40,"sttModel":"ggml-base.en-q5_1.bin"}"#.utf8))
    check(old.memory == ["use Mail"] && old.speakReplies && old.maxSteps == 200 && old.sttModel == "", "1.0 config migrates (memory kept, replies on, recommended model)")
} catch { check(false, "settings decode threw \(error)") }

// Speech model recommendation by chip and memory; "" (Recommended) resolves to a model that is on disk.
check(WhisperModel.recommended(chip: "Apple M4", ramGB: 24).id.contains("turbo"), "16 GB+ M4 gets Turbo")
check(WhisperModel.recommended(chip: "Apple M2", ramGB: 8).id.contains("small"), "8 GB MacBook Air gets small")
check(WhisperModel.recommended(chip: "Apple M1", ramGB: 16).id.contains("small"), "plain M1 gets small")
check(WhisperModel.recommended(chip: "Intel(R) Core(TM) i5", ramGB: 8).id.contains("base"), "8 GB Intel gets base")
check(WhisperModel.resolve("ggml-large-v3-q5_0.bin").installed, "a missing choice falls back to an installed model")
check(Kokoro.voice(999) == Kokoro.englishVoices().first?.id ?? 0, "unknown voice falls back to the first English voice")

// Word accuracy metric used by the STT benchmark.
check(Bench.wordAccuracy("open safari now", "Open Safari, now.") == 1, "word accuracy exact")
check(Bench.wordAccuracy("open safari now", "open safari") < 1, "word accuracy drop")

// End of turn: generous, and longer when the words so far trail off. Nothing acts on a pause mid-sentence.
check(Listener.endOfTurn(after: "Open Safari.", base: 1.6) == 1.6, "a finished sentence ends after the base pause")
check(Listener.endOfTurn(after: "Open Safari and", base: 0.8) >= 1.4, "a trailing 'and' waits longer")
check(Listener.unfinished("Open Safari, um") && Listener.unfinished("search for,") && Listener.unfinished("open the..."), "fillers, commas and ellipses are unfinished")
check(!Listener.unfinished("Search for pancake recipes.") && !Listener.unfinished(""), "a complete request is finished")
check(Listener.defaultSilence >= 0.6 && Listener.defaultSilence <= 1.0, "default end-of-turn pause is short (0.6-1.0 s) but not hair-trigger")

check(Whisper.collapseRepeats("Open calculator. No weight. No weight. No weight.") == "Open calculator. No weight.", "looping drafts collapse")
check(Whisper.collapseRepeats("Open Safari and... Um...") == "Open Safari and... Um...", "drafts without repeats are unchanged")

// Whisper hallucination filter.
check(Whisper.clean(" [BLANK_AUDIO] ") == "", "blank audio filtered")
check(Whisper.clean(" Click the blue button. ") == "Click the blue button.", "text kept")

// CLI providers: conversation flattening and both CLIs' JSON event formats.
do {
    let f = CLIModel.flatten([ChatMessage(.system, "SYS"), ChatMessage(.user, "open safari"), ChatMessage(.assistant, "{\"done\":false}"),
                              ChatMessage(.user, "Continue.", jpeg: Data([1, 2]))])
    check(f.system == "SYS" && f.prompt.contains("User: open safari") && f.prompt.hasSuffix("Now:\nContinue.") && f.jpeg == Data([1, 2]), "flatten keeps history and newest image")
    var u = Usage(), text = "", failure: String?
    let delta = CLIModel.claudeEvent(["type": "stream_event", "event": ["type": "content_block_delta", "delta": ["type": "text_delta", "text": "{\"st"]]], &u, &text, &failure)
    _ = CLIModel.claudeEvent(["type": "result", "is_error": false, "result": "{\"st", "usage": ["input_tokens": 2, "cache_read_input_tokens": 1000, "output_tokens": 40]], &u, &text, &failure)
    check(delta == "{\"st" && text == "{\"st" && u.input == 1002 && u.cached == 1000 && u.output == 40 && failure == nil, "claude stream-json deltas + usage")
    var u3 = Usage(), t3 = "", f3: String?
    _ = CLIModel.claudeEvent(["type": "stream_event", "event": ["type": "message_start", "message": ["usage": ["input_tokens": 2, "cache_creation_input_tokens": 500, "cache_read_input_tokens": 1000]]]], &u3, &t3, &f3)
    check(u3.input == 1502, "claude message_start counts cached input")
    check(CLIModel.isMessageStop(["type": "stream_event", "event": ["type": "message_stop"]]) && !CLIModel.isMessageStop(["type": "result"]), "claude reply ends at message_stop")
    check(CLIModel.claudeArgs(system: "S", model: "haiku").suffix(2) == ["--effort", "low"], "claude runs at low effort")
    _ = CLIModel.claudeEvent(["type": "result", "is_error": true, "result": "Not logged in"], &u, &text, &failure)
    check(failure == "Not logged in", "claude error surfaces")
    var u2 = Usage(), t2 = "", f2: String?
    let c = CLIModel.codexEvent(["type": "item.completed", "item": ["type": "agent_message", "text": "{\"done\":true}"]], &u2, &t2, &f2)
    _ = CLIModel.codexEvent(["type": "turn.completed", "usage": ["input_tokens": 900, "cached_input_tokens": 800, "output_tokens": 12]], &u2, &t2, &f2)
    check(c == "{\"done\":true}" && u2.input == 900 && u2.cached == 800 && f2 == nil, "codex exec --json message + usage")
    _ = CLIModel.codexEvent(["type": "turn.failed", "error": ["message": "auth required"]], &u2, &t2, &f2)
    check(f2 == "auth required", "codex failure surfaces")
}

// "Screen unchanged" must notice small changes, e.g. two new digits on a calculator.
do {
    func image(dot: Bool) -> CGImage {
        let ctx = CGContext(data: nil, width: 1024, height: 576, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(gray: 0.2, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 1024, height: 576))
        if dot { ctx.setFillColor(CGColor(gray: 1, alpha: 1)); ctx.fill(CGRect(x: 500, y: 300, width: 6, height: 9)) }
        return ctx.makeImage()!
    }
    check(Screen.contentHash(image(dot: false)) == Screen.contentHash(image(dot: false)), "same screen, same hash")
    check(Screen.contentHash(image(dot: false)) != Screen.contentHash(image(dot: true)), "a 6x9 px change is detected")
}


// Model replies are read whole and every action is checked before any runs.
do {
    let r0 = Agent.review("", width: 1024, height: 576)
    check(r0.problem != nil && !r0.invalid, "empty reply is rejected")
    let cut = Agent.review(#"{"status":"Open","actions":[{"click":[10,2"#, width: 1024, height: 576)
    check(cut.problem?.contains("cut off") == true && cut.actions.isEmpty, "a cut-off reply runs nothing")
    check(Agent.review("Sure, I'll open Safari.", width: 1024, height: 576).prose, "plain text is flagged as prose")
    let bad = Agent.review(#"{"actions":[{"open":"Notes"},{"click":"abc"}],"done":false}"#, width: 1024, height: 576)
    check(bad.invalid && bad.problem?.contains("click needs 2 numbers") == true, "invalid click args are named")
    let off = Agent.review(#"{"actions":[{"click":[1500,900]}]}"#, width: 1024, height: 576)
    check(off.invalid && off.problem?.contains("outside the 1024x576") == true, "off-screenshot coordinates are rejected")
    let ok = Agent.review(#"{"actions":[{"click":{"x":10,"y":20}},{"click":["5","6"]},{"press":"Return"},{"type":"hi","key":"return"},{"wait":"1"}],"done":false}"#, width: 1024, height: 576)
    check(ok.problem == nil && ok.actions.count == 6, "coordinate objects, numeric strings, aliases and combined actions are accepted (\(ok.actions.count))")
    check(ok.actions[3]["type"] as? String == "hi" && ok.actions[4]["key"] as? String == "return", "combined type+key runs type first")
    check(Agent.review(#"{"actions":[{"key":"cmd+banana"}]}"#, width: 1024, height: 576).problem?.contains("unknown key") == true, "unknown key names are rejected")
    check(Agent.review(#"{"actions":[{"fly":[1,2]}]}"#, width: 1024, height: 576).problem?.contains("unknown action") == true, "unknown actions are rejected")
    check(InputDriver.parseCombo("cmd++")?.0 == 24 && InputDriver.parseCombo("page down")?.0 == 121 && InputDriver.parseCombo("arrowdown")?.0 == 125, "key aliases")
}

// Agent loop replays: scripted model replies through the real loop (real screenshots, input in dry-run mode).
final class Script: @unchecked Sendable {
    let replies: [String]; var prompts: [String] = []; let lock = NSLock()
    init(_ r: [String]) { replies = r }
    func next(_ m: [ChatMessage]) -> String { lock.withLock { prompts.append(m.last?.text ?? ""); return prompts.count <= replies.count ? replies[prompts.count - 1] : #"{"done":true}"# } }
}
func replay(_ replies: [String]) async -> (events: [String], prompts: [String]) {
    var s = Settings(); s.dryRun = true; s.useMemory = false
    let agent = Agent(settings: s)
    let script = Script(replies), log = Script([])
    agent.scriptedModel = { script.next($0) }
    agent.onEvent = { e in log.lock.withLock { log.prompts.append("\(e)") } }
    agent.send("do the thing")
    for _ in 0..<400 where agent.isRunning || log.lock.withLock({ log.prompts.isEmpty }) { try? await Task.sleep(nanoseconds: 50_000_000) }
    return (log.lock.withLock { log.prompts }, script.lock.withLock { script.prompts })
}
if CommandLine.arguments.contains("--no-screen") { print("skipping agent replays (--no-screen)") } else {
    let step = #"{"status":"Do it","seen":"start","actions":[{"click":[10,10]}],"note":"clicked","done":false}"#
    let done = #"{"status":"Do it","seen":"all done","say":"Finished.","actions":[],"done":true}"#
    var r = await replay(["", #"{"status":"Do it","actions":[{"click":[1"#, step, done])
    check(r.events.contains { $0.hasPrefix("done(") } && !r.events.contains { $0.hasPrefix("error(") }, "recovers from an empty and a cut-off reply")
    check(r.prompts.count == 4 && r.prompts[1].contains("was not used") && r.prompts[2].contains("cut off"), "the reason is fed back to the model")
    r = await replay([#"{"actions":[{"click":"here"}]}"#, step, done])
    check(r.events.contains { $0.hasPrefix("done(") } && r.prompts[1].contains("click needs 2 numbers"), "invalid action: error fed back, retried once, then finishes")
    r = await replay([#"{"actions":[{"click":"here"}]}"#, #"{"actions":[{"click":[99999,1]}]}"#, done])
    check(r.events.contains { $0.contains("error(\"Stopped: the model kept sending actions") } && r.prompts.count == 2, "a second invalid reply stops with a clear message")
    r = await replay(["I opened it for you.", "It is open now."])
    check(r.events.contains { $0.contains("done(\"It is open now.") } && r.prompts.count == 2, "plain text twice is taken as the answer")
    r = await replay([#"{"say":"Which account should I use?","actions":[],"done":false}"#])
    check(r.prompts.count == 1 && !r.events.contains { $0.hasPrefix("error(") }, "a question waits for the user instead of looping")
    r = await replay([step, #"{"seen":"x","actions":[],"done":false}"#, #"{"actions":[],"done":false}"#, #"{"actions":[],"done":false}"#])
    check(r.prompts[2].contains("You sent no actions") && r.events.contains { $0.contains("stopped making progress") }, "a stalled model is nudged, then stopped with a reason")
    r = await replay(Array(repeating: step, count: 8) + [#"{"actions":[],"done":true}"#, done])
    check(r.prompts.count == 10 && r.prompts[9].contains("You said the task is done"), "a long task re-checks once before ending (\(r.prompts.count): \(r.prompts.last ?? ""))")
    r = await replay([step, step, step, #"{"say":"Done.","actions":[],"done":true}"#, done])
    check(r.prompts.count == 4, "a short task or a spoken answer ends without a re-check")
    check(r.prompts[3].contains("exactly the same actions three times"), "the same click three steps running is called out")
    r = await replay([#"{"seen":"list","found":"Asahi Ramen 4.9 Brookline","actions":[{"click":[10,10]}],"note":"read list","done":false}"#, step, done])
    check(r.prompts[1].contains("Asahi Ramen 4.9 Brookline") && r.prompts[2].contains("Asahi Ramen 4.9 Brookline"), "facts found on one screen are carried to later steps")
    r = await replay([#"{"plan":"open app; type; save","actions":[{"move":[5,5]}],"done":false}"#, done])
    check(r.prompts[1].contains("Your plan: open app; type; save"), "the plan is shown back every step")
    check(r.prompts[0].hasPrefix("NEW REQUEST") && !r.prompts[1].contains("NEW REQUEST"), "a new request is marked once, so old tasks aren't redone")

    // Zoom: a region capture maps its own coordinates back to the right screen points; screens are listed.
    do {
        let main = CGDisplayBounds(CGMainDisplayID())
        let area = CGRect(x: main.minX + 100, y: main.minY + 50, width: 300, height: 150)
        if let z = try? await Screen.capture(maxWidth: 1600, display: CGMainDisplayID(), region: area) {
            let p = z.toScreen(Double(z.pixelSize.width) / 2, Double(z.pixelSize.height) / 2)
            check(abs(p.x - area.midX) < 1 && abs(p.y - area.midY) < 1 && z.pixelSize.width >= 300, "zoomed capture maps its center to the area's center (\(p))")
        } else { check(false, "zoomed capture works") }
        let ds = Screen.displays()
        check(!ds.isEmpty && ds[0].number == 1 && ds.allSatisfy { !$0.name.isEmpty }, "screens are listed (\(ds.map(\.name)))")
        check(Agent.problem(["zoom": [1, 2]], width: 100, height: 100) != nil && Agent.problem(["zoom": [1, 2, 30, 30]], width: 100, height: 100) == nil, "zoom needs x,y,w,h")
        check(Agent.review(#"{"actions":[{"press":4}],"done":false}"#, width: 100, height: 100).actions.first?["press"] != nil, "press isn't read as a keyboard key")
        check(Agent.review("<invoke name=\"noop\"/></invoke>", width: 100, height: 100).problem?.contains("garbled") == true && !Agent.review("<invoke name=\"noop\"/>", width: 100, height: 100).prose, "garbled replies are retried, never spoken")
        check(Agent.review("<invoke name=\"none\"></invoke> ```json {\"say\":\"\",\"actions\":[{\"key\":\"escape\"}],\"done\":false}```", width: 100, height: 100).actions.count == 1, "JSON after stray markup is kept, not retried")
        check(QuickCommand.parse("Open Messages.") == .openApp("messages") && QuickCommand.parse("can you open the messages app please") == .openApp("messages"), "quick: open an app")
        check(QuickCommand.parse("Close this tab.") == .key("cmd+w", done: "Closed the tab.", browserOnly: true) && QuickCommand.parse("new tab") == .key("cmd+t", done: "Opened a new tab.", browserOnly: true), "quick: tab keys")
        check(QuickCommand.parse("go to wikipedia.org") == .openURL("https://wikipedia.org") && QuickCommand.parse("Quit TextEdit") == .quit("textedit", exact: false) && QuickCommand.parse("switch to Zen") == .openApp("zen"), "quick: sites, quitting, switching")
        check(QuickCommand.parse("open Notes and make a grocery list") == nil && QuickCommand.parse("go to wikipedia.org and search for cats") == nil && QuickCommand.parse("open my resume notes in Obsidian") == nil && QuickCommand.parse("close it") == .quit("it", exact: true) && QuickCommand.parse("open it") == nil && QuickCommand.parse("what's on my screen") == nil, "quick: real tasks go to the model")
        check(QuickCommand.parseAll("I see. Go back to messages.") == [.openApp("messages")] && QuickCommand.parseAll("I see. Close my calendar.") == [.quit("calendar", exact: true)], "quick: small talk before a request is skipped")
        check(QuickCommand.parseAll("Okay, close this tab and go back to messages.") == [.key("cmd+w", done: "Closed the tab.", browserOnly: true), .openApp("messages")], "quick: two simple steps in one request")
        check(QuickCommand.parseAll("Go to YouTube.") == [.openApp("youtube")] && QuickCommand.parseAll("Scroll down.") == [.scroll(-10)] && QuickCommand.parseAll("go to wikipedia.org") == [.openURL("https://wikipedia.org")], "quick: sites and scrolling")
        check(QuickCommand.parseAll("Okay, click out of the reply thread and keep scrolling very slowly.") == nil && QuickCommand.parseAll("open zen and close all tabs except grad applications") == nil && QuickCommand.parseAll("Interesting.") == nil && QuickCommand.parseAll("Check my calendar.") == nil, "quick: mixed requests go to the model")
        check(QuickCommand.isStop("Wait, stop.") && QuickCommand.isStop("Stop.") && !QuickCommand.isStop("stop the video"), "quick: stop")
        check(QuickCommand.bestMatch("chrome", in: ["Google Chrome", "Safari"]) == "Google Chrome" && QuickCommand.bestMatch("text edit", in: ["TextEdit"]) == "TextEdit" && QuickCommand.bestMatch("google", in: ["Google Chrome", "Google Drive"]) == nil && QuickCommand.bestMatch("resume", in: ["Obsidian"]) == nil, "quick: spoken app names")
        check(Agent.isDestructive(["key": "cmd+w"]) && Agent.isDestructive(["key": "backspace"]) && Agent.isDestructive(["key": "cmd+backspace"]) && !Agent.isDestructive(["key": "cmd+t"]) && !Agent.isDestructive(["click": [1, 2]]), "closing and deleting keys are recognised")
        check(Agent.isDestructive(["press": 3, "_label": "Discard drafts"]) && !Agent.isDestructive(["press": 3, "_label": "Compose"]), "delete buttons pressed from the list count as deleting")
        check(Agent.isSelecting(["drag": [1, 2, 3, 4]]) && Agent.isSelecting(["key": "shift+down"]) && Agent.isSelecting(["key": "cmd+a"]) && !Agent.isSelecting(["key": "down"]), "selections are recognised")
        check(Agent.problem(["window": ["Obsidian", "monitor"]], width: 100, height: 100) == nil && Agent.problem(["window": ["Obsidian", 2]], width: 100, height: 100) == nil && Agent.problem(["window": ["Obsidian", 1, 2]], width: 100, height: 100) != nil, "window can move an app to another screen")
        check(Agent.problem(["press": 3], width: 100, height: 100) == nil && Agent.problem(["press": "x"], width: 100, height: 100) != nil, "press takes an element number")
        check(Agent.problem(["screen": 2], width: 100, height: 100) == nil && Agent.problem(["screen": "monitor"], width: 100, height: 100) == nil, "screen takes a number or a name")
    }

    // A long multi-part request keeps its last part on later steps.
    do {
        var s = Settings(); s.dryRun = true; s.useMemory = false
        let agent = Agent(settings: s)
        let seen = Script([step, done])
        agent.scriptedModel = { seen.next($0) }
        let long = String(repeating: "find three places and write them in a new note, ", count: 6) + "then draft an email to myself"
        agent.send(long)
        for _ in 0..<200 where agent.isRunning || seen.lock.withLock({ seen.prompts.isEmpty }) { try? await Task.sleep(nanoseconds: 50_000_000) }
        let p = seen.lock.withLock { seen.prompts }
        check(p.count >= 2 && p[1].contains("then draft an email to myself"), "a long request isn't cut short on later steps")
    }

    // A request split by a pause: the second half arrives while the model is answering the first.
    do {
        var s = Settings(); s.dryRun = true; s.useMemory = false
        let agent = Agent(settings: s)
        let seen = Script([])
        agent.scriptedModel = { m in
            let n = seen.lock.withLock { seen.prompts.append(m.last?.text ?? ""); return seen.prompts.count }
            if n == 1 { try await Task.sleep(nanoseconds: 3_000_000_000) }
            return done
        }
        agent.send("check my email from")
        for _ in 0..<100 where seen.lock.withLock({ seen.prompts.isEmpty }) { try? await Task.sleep(nanoseconds: 20_000_000) }
        agent.send("UT Austin admissions")
        for _ in 0..<200 where agent.isRunning { try? await Task.sleep(nanoseconds: 50_000_000) }
        let p = seen.lock.withLock { seen.prompts }
        check(p.count == 2 && p[1].contains("check my email from") && p[1].contains("UT Austin admissions"), "a request cut by a pause reaches the model whole (\(p.last ?? ""))")
    }
}

// Deciding whether a turn is you. Scores from a real session: you over music 0.22-0.39, "open Spotify" 0.45, the Mac's own sound under 0.2.
do {
    let old = VoicePrint.threshold; VoicePrint.threshold = 0.46; defer { VoicePrint.threshold = old }
    check(VoicePrint.accepts(0.45, share: nil, known: false), "voice: just under the line still counts")
    check(VoicePrint.accepts(0.22, share: 0.5, known: false), "voice: you talking over the Mac's sound")
    check(!VoicePrint.accepts(0.19, share: 0.01, known: true) && !VoicePrint.accepts(0.17, share: 0.5, known: true), "voice: the Mac's own sound is ignored")
    check(!VoicePrint.accepts(0.31, share: nil, known: false) && VoicePrint.accepts(0.31, share: nil, known: true), "voice: unsure only passes for plain commands")
    check(QuickCommand.isKnown("Pause the music.") && QuickCommand.isKnown("Stop.") && QuickCommand.isKnown("Open Spotify.") && !QuickCommand.isKnown("It's a very basic problem.") && !QuickCommand.isKnown(""), "voice: plain commands")
    let loud = (0..<16000).map { 0.1 * sin(Float($0) * 0.3) }, quiet = [Float](repeating: 0, count: 16000)
    check((15000...18000).contains(VoicePrint.voiced(quiet + loud + quiet).count), "voice: pauses are cut out")
}

// Echo removal: noise played by the Mac reaches the mic late, quieter and smeared; a voice (tone) on top must survive.
do {
    var seed: UInt32 = 7
    func noise() -> Float { seed = seed &* 1664525 &+ 1013904223; return (Float(seed >> 8) / Float(1 << 24) - 0.5) * 0.4 }
    let total = 16000 * 6
    let ref = (0..<total).map { _ in noise() }
    let tone = (0..<total).map { $0 >= 16000 * 4 ? 0.03 * sin(Float($0) * 0.2) : 0 }
    let mic = (0..<total).map { i in tone[i] + (i >= 1200 ? 0.4 * ref[i - 900] + 0.2 * ref[i - 1000] - 0.1 * ref[i - 1200] : 0) }
    let er = EchoRemover(); var out: [Float] = []
    for i in stride(from: 0, to: total, by: 1600) {
        er.playing(Array(ref[i..<(i + 1600)]), at: 100 + Double(i) / 16000)
        out += er.clean(Array(mic[i..<(i + 1600)]), at: 100 + Double(i) / 16000)
    }
    func rms(_ x: ArraySlice<Float>) -> Float { sqrt(x.reduce(0) { $0 + $1 * $1 } / Float(x.count)) }
    let r = 48000..<62000, v = 66000..<80000
    check(rms(out[r]) < rms(mic[r]) * 0.05, "echo: the Mac's sound is removed (\(rms(mic[r])) -> \(rms(out[r])))")
    check(abs(rms(out[v]) - rms(tone[v])) < rms(tone[v]) * 0.35, "echo: your voice is kept (\(rms(tone[v])) -> \(rms(out[v])))")
    let rest = er.pause()
    check(out.count + rest.count >= total - 1 && out.count + rest.count <= total + 1, "echo: no mic audio is lost")
}

print("\(passed) passed, \(failures) failed")
exit(failures == 0 ? 0 : 1)
