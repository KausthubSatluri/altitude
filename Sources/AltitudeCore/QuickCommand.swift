import AppKit
import Foundation

/// Simple, unambiguous requests ("open Messages", "close this tab", "copy") done straight away, without a
/// screenshot or a model call: well under a second instead of several. Anything longer or unclear goes to the model.
public enum QuickCommand: Equatable, Sendable {
    case openApp(String)                 // the name as spoken; resolved to an installed app when run
    case openURL(String)
    case quit(String, exact: Bool)       // "close X" only quits an app named exactly X
    case key(String, done: String, browserOnly: Bool)
    case missionControl

    static let keys: [(phrases: [String], combo: String, done: String, browser: Bool)] = [
        (["new tab", "open a new tab", "open new tab", "open a tab", "new browser tab"], "cmd+t", "Opened a new tab.", true),
        (["close this tab", "close the tab", "close tab", "close current tab", "close the current tab"], "cmd+w", "Closed the tab.", true),
        (["reopen the tab", "reopen that tab", "reopen tab", "reopen the last tab", "reopen the closed tab", "reopen closed tab",
          "reopen the last closed tab", "undo close tab", "bring back that tab", "bring back the tab"], "cmd+shift+t", "Reopened the tab.", true),
        (["close this window", "close the window", "close window"], "cmd+w", "Closed the window.", false),
        (["go back", "back", "go back a page", "previous page"], "cmd+[", "Went back.", true),
        (["go forward", "forward", "next page"], "cmd+]", "Went forward.", true),
        (["reload", "refresh", "reload the page", "refresh the page", "reload this page", "refresh this page", "reload page", "refresh page"], "cmd+r", "Reloaded.", true),
        (["copy", "copy that", "copy this", "copy it"], "cmd+c", "Copied.", false),
        (["paste", "paste that", "paste it", "paste here"], "cmd+v", "Pasted.", false),
        (["undo", "undo that", "undo it"], "cmd+z", "Undone.", false),
        (["redo", "redo that"], "cmd+shift+z", "Redone.", false),
        (["minimize", "minimize this", "minimize this window", "minimize the window", "minimise", "minimise this window", "minimise the window"], "cmd+m", "Minimized.", false),
        (["hide this app", "hide this", "hide it"], "cmd+h", "Hidden.", false),
    ]

    /// The request in its simplest form: lower case, no punctuation, fillers ("please", "can you") removed.
    static func normalize(_ text: String) -> String {
        var t = text.lowercased().replacingOccurrences(of: "’", with: "'")
        t = t.components(separatedBy: CharacterSet(charactersIn: ",!?;\"")).joined(separator: " ")
        t = t.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        while t.hasSuffix(".") { t.removeLast() }
        var changed = true
        while changed {
            changed = false
            for p in ["hey altitude ", "altitude ", "okay ", "ok ", "please ", "can you ", "could you ", "would you ", "will you ", "go ahead and ", "just ", "now "]
            where t.hasPrefix(p) { t.removeFirst(p.count); changed = true }
            for s in [" please", " for me", " now", " thanks", " thank you"] where t.hasSuffix(s) { t.removeLast(s.count); changed = true }
        }
        return t.trimmingCharacters(in: .whitespaces)
    }

    public static func parse(_ text: String) -> QuickCommand? {
        let t = normalize(text)
        guard !t.isEmpty, t.count <= 60 else { return nil }
        for k in keys where k.phrases.contains(t) { return .key(k.combo, done: k.done, browserOnly: k.browser) }
        if ["mission control", "show mission control", "open mission control", "show me mission control", "show all windows",
            "show me all windows", "show all my windows", "show me all my windows"].contains(t) { return .missionControl }
        // More than one thing to do ("open Notes and make a list") is a real task.
        var body = t
        for p in ["switch to ", "go to "] where body.hasPrefix(p) { body.removeFirst(p.count) }
        if body.split(separator: " ").contains(where: { ["and", "then", "with", "about", "to", "in", "on", "from", "where", "that", "which", "if", "but", "also"].contains(String($0)) }) { return nil }
        func rest(after verbs: [String]) -> String? {
            for v in verbs where t.hasPrefix(v + " ") {
                var r = String(t.dropFirst(v.count + 1))
                for a in ["the ", "my ", "up "] where r.hasPrefix(a) { r.removeFirst(a.count) }
                for s in [" app", " application", " browser"] where r.hasSuffix(s) && r.count > s.count { r.removeLast(s.count) }
                r = r.trimmingCharacters(in: .whitespaces)
                return r.isEmpty || r.split(separator: " ").count > 4 ? nil : r
            }
            return nil
        }
        if let r = rest(after: ["quit", "force quit", "exit"]) { return .quit(r, exact: false) }
        if let r = rest(after: ["close"]) { return .quit(r, exact: true) }
        if let r = rest(after: ["open", "launch", "start", "switch to", "go to", "bring up", "pull up"]) {
            if isURL(r) { return .openURL(r.hasPrefix("http") ? r : "https://" + r) }
            if r.split(separator: " ").count > 3 || ["it", "this", "that", "a", "new"].contains(r) { return nil }
            return .openApp(r)
        }
        return nil
    }

    static func isURL(_ s: String) -> Bool {
        if s.hasPrefix("http://") || s.hasPrefix("https://") { return !s.contains(" ") }
        guard !s.contains(" "), let dot = s.lastIndex(of: "."), s.firstIndex(of: ".") != s.startIndex else { return false }
        let tld = s[s.index(after: dot)...].prefix { $0 != "/" }
        return tld.count >= 2 && tld.allSatisfy(\.isLetter)
    }

    // MARK: Finding apps

    nonisolated(unsafe) static var installed: [(name: String, url: URL)]?

    /// Apps in the usual folders, by their file name ("Google Chrome").
    static func installedApps() -> [(name: String, url: URL)] {
        if let c = installed { return c }
        let fm = FileManager.default
        var out: [(String, URL)] = []
        let dirs = ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities",
                    "/System/Library/CoreServices/Applications", NSHomeDirectory() + "/Applications"]
        for d in dirs {
            for f in (try? fm.contentsOfDirectory(atPath: d)) ?? [] where f.hasSuffix(".app") {
                out.append((String(f.dropLast(4)), URL(fileURLWithPath: d).appendingPathComponent(f)))
            }
        }
        out.append(("Finder", URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")))
        installed = out
        return out
    }

    static func squash(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }

    /// One app matching a spoken name: an exact name, else the only app with that whole word in its name
    /// ("chrome" → Google Chrome). nil when there's no match or several.
    public static func bestMatch(_ spoken: String, in names: [String]) -> String? {
        let q = squash(spoken)
        guard !q.isEmpty else { return nil }
        if let n = names.first(where: { squash($0) == q }) { return n }
        let words = Set(spoken.lowercased().split(separator: " ").map(String.init))
        let hits = Set(names.filter { name in
            let w = name.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
            return words.count == 1 ? w.contains(q) : Set(w).isSuperset(of: words)
        })
        return hits.count == 1 ? hits.first : nil
    }

    static func findApp(_ spoken: String) -> URL? {
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        let runNames = running.compactMap(\.localizedName)
        if let n = bestMatch(spoken, in: runNames), let u = running.first(where: { $0.localizedName == n })?.bundleURL { return u }
        let apps = installedApps()
        guard let n = bestMatch(spoken, in: apps.map(\.name)) else { return nil }
        return apps.first { $0.name == n }?.url
    }

    static func runningApp(_ spoken: String, exact: Bool) -> NSRunningApplication? {
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.processIdentifier != getpid() }
        let names = running.compactMap(\.localizedName)
        let n = exact ? names.first { squash($0) == squash(spoken) } : bestMatch(spoken, in: names)
        return n.flatMap { n in running.first { $0.localizedName == n } }
    }
}
