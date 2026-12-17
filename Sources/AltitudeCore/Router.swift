import Foundation

/// Picks how much model a request needs, with no model call (a classifier call would cost more time than it saves).
/// Light: one short, direct action on what's on screen ("click the first video", "pause the video", "type hello").
/// Everything else (questions, reading, writing, several steps, conditions) goes to the chosen, stronger model.
public enum Router {
    static let actionVerbs: Set<String> = ["click", "press", "tap", "hit", "select", "choose", "pick", "open", "close", "scroll", "type", "enter",
        "play", "pause", "resume", "stop", "mute", "unmute", "skip", "go", "switch", "show", "hide", "move", "minimize", "maximize",
        "expand", "collapse", "zoom", "turn", "toggle", "check", "uncheck", "like", "start", "exit", "quit", "back", "focus", "clear", "delete", "remove"]
    /// Words that mean reading, judging, writing or planning: the stronger model.
    static let hardWords: Set<String> = ["find", "search", "look", "compare", "summarize", "summary", "summarise", "read", "write", "draft", "reply",
        "respond", "email", "message", "text", "send", "all", "every", "each", "except", "excluding", "unless", "best", "cheapest", "organize",
        "organise", "plan", "research", "fill", "book", "buy", "order", "schedule", "explain", "why", "how", "what", "which", "who", "where", "when",
        "translate", "fix", "edit", "rewrite", "sort", "group", "arrange", "list", "count", "remind", "until", "while", "slowly", "keep", "if", "and", "then"]
    // "delete"/"remove" are kept off the light model: deleting the wrong thing can't be undone.
    static let risky: Set<String> = ["delete", "remove", "clear", "send", "buy", "pay", "submit", "post"]

    public static func isLight(_ text: String) -> Bool {
        let t = QuickCommand.normalize(text)
        let words = t.split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "'" }).map(String.init)
        guard let first = words.first, words.count <= 8, !text.contains("?") else { return false }
        if !actionVerbs.contains(first) || risky.contains(first) { return false }
        return !words.contains(where: { hardWords.contains($0) || risky.contains($0) })
    }
}
