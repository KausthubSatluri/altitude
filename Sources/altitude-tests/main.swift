import CoreGraphics
// Assert-based tests (Command Line Tools ship no XCTest). Run: swift run altitude-tests
import Foundation
import AltitudeCore

// `altitude-tests bench`: startup, capture, STT, TTS and first-token numbers (written to bench.json).
if CommandLine.arguments.dropFirst().first == "bench" {
    await Bench.run(settings: Settings.load())
    exit(0)
}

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
    check(s.activeProvider == "openai" && s.ttsSpeed == 1.3 && s.maxSteps == 40, "partial config decodes with defaults")
} catch { check(false, "settings decode threw \(error)") }

// Word accuracy metric used by the STT benchmark.
check(Bench.wordAccuracy("open safari now", "Open Safari, now.") == 1, "word accuracy exact")
check(Bench.wordAccuracy("open safari now", "open safari") < 1, "word accuracy drop")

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
    _ = CLIModel.claudeEvent(["type": "result", "is_error": true, "result": "Not logged in"], &u, &text, &failure)
    check(failure == "Not logged in", "claude error surfaces")
    var u2 = Usage(), t2 = "", f2: String?
    let c = CLIModel.codexEvent(["type": "item.completed", "item": ["type": "agent_message", "text": "{\"done\":true}"]], &u2, &t2, &f2)
    _ = CLIModel.codexEvent(["type": "turn.completed", "usage": ["input_tokens": 900, "cached_input_tokens": 800, "output_tokens": 12]], &u2, &t2, &f2)
    check(c == "{\"done\":true}" && u2.input == 900 && u2.cached == 800 && f2 == nil, "codex exec --json message + usage")
    _ = CLIModel.codexEvent(["type": "turn.failed", "error": ["message": "auth required"]], &u2, &t2, &f2)
    check(f2 == "auth required", "codex failure surfaces")
}

// Conversation survives a relaunch: save, restore into a fresh window, and an empty window removes the file.
do {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("altitude-ctx-test.json")
    var a = ContextWindow(keepTurns: 4, budgetTokens: 100_000)
    a.append(user: "search Still for pancakes", reply: "{\"done\":true}", note: "searched pancakes")
    a.summary = "opened Still"
    a.save(to: url)
    var b = ContextWindow(keepTurns: 4, budgetTokens: 100_000); b.restore(from: url)
    check(b.turns.count == 1 && b.turns[0].user == "search Still for pancakes" && b.summary == "opened Still", "conversation restores after relaunch")
    var c = ContextWindow(keepTurns: 0, budgetTokens: 100_000); c.restore(from: url)
    check(c.turns.isEmpty && c.summary.contains("searched pancakes"), "restored conversation obeys smaller settings")
    b.reset(); b.save(to: url)
    check(!FileManager.default.fileExists(atPath: url.path), "reset deletes the saved conversation")
}

// Conversations: save/load order, crash recovery, delete, and import of the old single history.
do {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("altitude-conv-test-\(UUID().uuidString)")
    let store = ConversationStore(dir: dir)
    var a = Conversation(title: "older"); a.updated = Date(timeIntervalSinceNow: -60)
    var b = Conversation(title: "newer"); b.runs = [Run(instruction: "left running")]   // never finished
    store.save(a); store.save(b)
    let all = store.loadAll()
    check(all.map(\.title) == ["newer", "older"], "conversations load newest first")
    check(all[0].runs[0].outcome == .stopped && all[0].runs[0].finished != nil, "a run left running is marked stopped")
    store.delete(a.id)
    check(store.loadAll().count == 1, "delete removes a conversation")

    var r1 = Run(instruction: "first"); r1.finished = Date(timeIntervalSinceNow: -30)
    var r2 = Run(instruction: "second"); r2.finished = Date()
    let runsFile = dir.appendingPathComponent("runs.json"), ctx = dir.appendingPathComponent("conversation.json")
    try? JSONEncoder().encode([r2, r1]).write(to: runsFile)   // old format: newest first
    try? Data("{}".utf8).write(to: ctx)
    store.migrate(runsFile: runsFile, contextFile: ctx)
    let imported = store.loadAll().first { $0.title == "Earlier tasks" }
    check(imported?.runs.map(\.instruction) == ["first", "second"] && FileManager.default.fileExists(atPath: store.contextFile(imported!.id).path)
          && !FileManager.default.fileExists(atPath: runsFile.path), "old history imports as one conversation")
    try? FileManager.default.removeItem(at: dir)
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

print("\(passed) passed, \(failures) failed")
exit(failures == 0 ? 0 : 1)
