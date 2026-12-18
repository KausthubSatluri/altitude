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
    /// What was heard without expecting the name is plainly something else ("Dead last again").
    static func soundsOrdinary(_ plain: String) -> Bool {
        let first = plain.lowercased().split(whereSeparator: { !$0.isLetter && $0 != "'" }).prefix(4)
        return first.contains { ["last", "loss", "lost", "less", "deadline", "deadlines", "did", "dad", "data", "daily", "details", "titles", "medals"].contains($0) }
    }
    /// Ordinary words with the same consonants.
    private static let everyday: Set<String> = ["did alice", "dad else", "dead loss", "did less", "dead less", "doodles", "diddles", "daddy less", "did lose", "dude alas"]

    /// "You are dismissed": end the session and go to sleep.
    public static func isDismissal(_ text: String) -> Bool {
        var t = text.lowercased().replacingOccurrences(of: "’", with: "'").filter { $0.isLetter || $0 == " " || $0 == "'" }
            .split(separator: " ").joined(separator: " ")
        if let rest = called(text), !rest.isEmpty { t = rest.lowercased().filter { $0.isLetter || $0 == " " || $0 == "'" } }
        for p in ["okay ", "ok ", "alright ", "all right ", "great ", "thanks ", "thank you ", "cool ", "that's all ", "that's it "] where t.hasPrefix(p) { t.removeFirst(p.count) }
        for e in [" daedalus", " now", " thanks", " thank you"] where t.hasSuffix(e) { t.removeLast(e.count) }
        return ["you are dismissed", "you're dismissed", "your dismissed", "you are dismiss", "you dismissed", "dismissed", "go to sleep", "you can go to sleep"].contains(t)
    }
}
