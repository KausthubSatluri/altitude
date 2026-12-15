import Foundation

/// One task from instruction to result, with every status and action step.
public struct Run: Identifiable, Codable, Equatable {
    public struct Step: Codable, Hashable {
        public var text: String, at: Date, isAction: Bool
        public init(text: String, at: Date, isAction: Bool) { self.text = text; self.at = at; self.isAction = isAction }
    }
    public enum Outcome: String, Codable { case running, done, stopped, failed }
    public var id = UUID()
    public var instruction: String
    public var started = Date()
    public var steps: [Step] = []
    public var finished: Date?
    public var tokens = 0
    public var outcome = Outcome.running
    public var reply: String?
    public init(instruction: String) { self.instruction = instruction }
    public var seconds: Double { (finished ?? Date()).timeIntervalSince(started) }
}

/// A conversation: its tasks in order. The model's compact context lives in a sibling file, so follow-ups work after a relaunch.
public struct Conversation: Identifiable, Codable, Equatable {
    public var id = UUID()
    public var title: String
    public var created = Date()
    public var updated = Date()
    public var runs: [Run] = []
    public init(title: String) { self.title = title }
    public var tokens: Int { runs.reduce(0) { $0 + $1.tokens } }
}

/// One JSON file per conversation (plus `<id>.context.json` for the model's context) in Application Support.
public struct ConversationStore {
    public let dir: URL
    public init(dir: URL = Paths.support.appendingPathComponent("conversations", isDirectory: true)) {
        self.dir = dir
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    public func file(_ id: UUID) -> URL { dir.appendingPathComponent("\(id.uuidString).json") }
    public func contextFile(_ id: UUID) -> URL { dir.appendingPathComponent("\(id.uuidString).context.json") }

    public func save(_ c: Conversation) { try? JSONEncoder().encode(c).write(to: file(c.id), options: .atomic) }
    public func delete(_ id: UUID) { for u in [file(id), contextFile(id)] { try? FileManager.default.removeItem(at: u) } }

    /// Newest first. A task left running by a quit or crash is marked stopped.
    public func loadAll() -> [Conversation] {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { $0.pathExtension == "json" && !$0.lastPathComponent.hasSuffix(".context.json") }
            .compactMap { try? JSONDecoder().decode(Conversation.self, from: Data(contentsOf: $0)) }
            .map { c in
                var c = c
                for i in c.runs.indices where c.runs[i].finished == nil {
                    c.runs[i].outcome = .stopped
                    c.runs[i].finished = c.runs[i].steps.last?.at ?? c.runs[i].started
                }
                return c
            }
            .sorted { $0.updated > $1.updated }
    }

    /// One-time import of the single history kept before conversations existed (`runs.json`, newest first, and `conversation.json`).
    public func migrate(runsFile: URL, contextFile old: URL) {
        let fm = FileManager.default
        defer { try? fm.removeItem(at: runsFile); try? fm.removeItem(at: old) }
        guard let data = try? Data(contentsOf: runsFile),
              let runs = try? JSONDecoder().decode([Run].self, from: data), let first = runs.last, let last = runs.first else { return }
        var c = Conversation(title: "Earlier tasks")
        c.runs = runs.reversed()
        c.created = first.started
        c.updated = last.finished ?? last.started
        save(c)
        try? fm.moveItem(at: old, to: contextFile(c.id))
    }
}
