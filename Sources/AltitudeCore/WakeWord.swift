import Foundation

/// Waking by name and being sent away: "Daedalus" opens the session, "You are dismissed" ends it.
public enum WakeWord {
    public static let name = "Daedalus"
    /// Given to Whisper before it listens: without it the name comes out as "Day Dallas" or "Deadliss".
    static let hint = "Daedalus, wake up."

    /// If `text` starts (or is a short call ending) with the name: what was said besides it, "" for just the name. nil: not called.
    /// Spelling is ignored: the name's consonants, d-d-l-s, must make up whole words ("Deedilus", "Day da lus").
    public static func called(_ text: String) -> String? {
        let words = text.split(whereSeparator: { $0.isWhitespace || $0 == "," }).map(String.init)
        guard !words.isEmpty else { return nil }
        func isName(_ w: ArraySlice<String>) -> Bool {
            var s = w.joined().lowercased().folding(options: .diacriticInsensitive, locale: nil).filter(\.isLetter)
            for p in ["hey", "okay", "ok", "day"] where s.hasPrefix(p + "d") && s.count >= p.count + 6 { s.removeFirst(p.count) }
            guard (5...11).contains(s.count), s.hasPrefix("d"), ["s", "z"].contains(s.last.map(String.init) ?? "") else { return false }
            let bones = s.filter { !"aeiouyhw".contains($0) }
            return ["ddls", "ddlss", "ddlz", "dddls", "ddlls", "ddllss"].contains(bones) && !everyday.contains(w.joined(separator: " ").lowercased().filter { $0.isLetter || $0 == " " })
        }
        var from = 0
        while from < min(2, words.count - 1), ["hey", "hi", "hello", "okay", "ok", "yo", "wake", "up", "oh", "um", "uh"].contains(words[from].lowercased().filter(\.isLetter)) { from += 1 }
        for n in 1...4 where from + n <= words.count && isName(words[from..<(from + n)]) {
            let rest = words[(from + n)...].joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: "\"\u{201C}\u{201D} "))
            return ["wake up", "wakeup", "are you there", "you there", "hello"].contains(rest.lowercased().filter { $0.isLetter || $0 == " " }) ? "" : rest
        }
        if words.count <= 5, let l = words.last, isName([l]) { return "" }   // "wake up, Daedalus"
        return nil
    }
    /// Whether what was heard without expecting the name sounds at all like it ("Day Dallas", "Deadliss", "Jaedalus"): a d or j
    /// sound, another d or t, then l and s. Asked of unfinished speech, where guesses are wilder.
    static func couldBe(_ plain: String) -> Bool {
        let s = plain.lowercased().folding(options: .diacriticInsensitive, locale: nil).filter(\.isLetter).prefix(16)
        return String(s).range(of: "^(?:hey|okay|ok|hi)?(?:d|j|th|h)[aeiouy]*(?:d|t|th)?[a-z]{0,4}l[a-z]{0,4}[sz]", options: .regularExpression) != nil
    }
    /// What was heard without expecting the name is plainly something else ("Dead last again").
    static func soundsOrdinary(_ plain: String) -> Bool {
        let first = plain.lowercased().split(whereSeparator: { !$0.isLetter && $0 != "'" }).prefix(4)
        return first.contains { ["last", "loss", "lost", "less", "deadline", "deadlines", "did", "dad", "data", "daily", "details", "titles", "medals"].contains($0) }
    }
    /// Ordinary words with the same consonants.
    private static let everyday: Set<String> = ["did alice", "dad else", "dead loss", "did less", "dead less", "doodles", "diddles", "daddy less", "did lose", "dude alas"]

    /// "Dismissed", on its own or as "you're / you are / your dismissed": end the session and go to sleep. Nothing longer, so
    /// "the case was dismissed" isn't one.
    public static func isDismissal(_ text: String) -> Bool {
        var t = text
        if let rest = called(text), !rest.isEmpty { t = rest }
        var w = t.lowercased().split(whereSeparator: { !$0.isLetter && $0 != "'" && $0 != "\u{2019}" }).map { $0.filter(\.isLetter) }
        let soft: Set<String> = ["okay", "ok", "alright", "great", "thanks", "thank", "you", "cool", "and", "now", "you're", "youre", "your", "are", "ur", "daedalus", "please", "that's", "thats", "all", "all", "right", "it", "for", "today"]
        if w == ["go", "to", "sleep"] || w == ["you", "can", "go", "to", "sleep"] { return true }
        guard w.count <= 7, let i = w.firstIndex(where: { $0 == "dismissed" || $0 == "dismiss" }) else { return false }
        if w[i] == "dismiss", i == 0 { return false }   // "dismiss" alone is for something on screen
        w.remove(at: i)
        return w.allSatisfy(soft.contains)
    }
}
