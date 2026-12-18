import Contacts
import CSherpa
import Foundation

// MARK: - Speech to text (NVIDIA Parakeet TDT 0.6B v2 via sherpa-onnx, in-process, on this Mac)

/// Local SkyDive: Parakeet is fast to load and very accurate for English. A few-second command decodes in a
/// fraction of the time Whisper Turbo needs, so it is cheap enough to also drive the live transcript.
/// Runs through the sherpa-onnx runtime Daedalus already ships for Kokoro: no new dependency.
public final class Parakeet: @unchecked Sendable {
    private let recognizer: OpaquePointer
    private let lock = NSLock()
    public let hotwordCount: Int

    public static let name = "Parakeet TDT 0.6B v2 (English)"
    public static let megabytes = 482
    public static let url = URL(string: "https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/sherpa-onnx-nemo-parakeet-tdt-0.6b-v2-int8.tar.bz2")!
    public static var defaultDir: URL { Paths.models.appendingPathComponent("parakeet-tdt-0.6b-v2-int8", isDirectory: true) }
    static let files = ["encoder.int8.onnx", "decoder.int8.onnx", "joiner.int8.onnx", "tokens.txt"]
    public static var installed: Bool {
        files.allSatisfy { FileManager.default.fileExists(atPath: defaultDir.appendingPathComponent($0).path) }
    }
    public static let runtimeAvailable = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "SherpaOnnxCreateOfflineRecognizer") != nil

    public init(dir: URL = Parakeet.defaultDir,
                threads: Int32 = Int32(ProcessInfo.processInfo.environment["ALTITUDE_STT_THREADS"] ?? "") ?? 4,
                hotwords: [String] = []) throws {
        guard Parakeet.runtimeAvailable else { throw ProviderError(message: "speech runtime unavailable on this Mac") }
        guard Parakeet.files.allSatisfy({ FileManager.default.fileExists(atPath: dir.appendingPathComponent($0).path) }) else {
            throw ProviderError(message: "the Parakeet speech model is missing in \(dir.path)")
        }

        let tokensURL = dir.appendingPathComponent("tokens.txt")
        var hotwordsFilePath: String?
        var bpeVocabPath: String?
        var activeHotwords = 0
        if !hotwords.isEmpty {
            let vocab = Parakeet.loadVocab(from: tokensURL)
            let validPhrases = Parakeet.filterHotwords(hotwords, vocab: vocab)
            if !validPhrases.isEmpty {
                let hwURL = Paths.cache.appendingPathComponent("parakeet-hotwords.txt")
                let bpeURL = Paths.cache.appendingPathComponent("parakeet-bpe.vocab")
                let content = validPhrases.joined(separator: "\n") + "\n"
                if (try? content.write(to: hwURL, atomically: true, encoding: .utf8)) != nil,
                   Parakeet.writeBPEVocab(from: tokensURL, to: bpeURL) {
                    hotwordsFilePath = hwURL.path
                    bpeVocabPath = bpeURL.path
                    activeHotwords = validPhrases.count
                }
            }
        }

        func makeRecognizer(useHotwords: String?, bpeVocab: String?) -> OpaquePointer? {
            var owned: [UnsafeMutablePointer<CChar>] = Parakeet.files.map { strdup(dir.appendingPathComponent($0).path) }
                + [strdup("cpu"), strdup("nemo_transducer")]
            let methodIdx = owned.count
            owned.append(strdup(useHotwords == nil ? "greedy_search" : "modified_beam_search"))
            var hotwordsIdx: Int?
            var unitIdx: Int?
            var bpeIdx: Int?
            if let useHotwords, let bpeVocab {
                hotwordsIdx = owned.count
                owned.append(strdup(useHotwords))
                unitIdx = owned.count
                owned.append(strdup("bpe"))
                bpeIdx = owned.count
                owned.append(strdup(bpeVocab))
            }
            defer { owned.forEach { free($0) } }

            var cfg = SherpaOnnxOfflineRecognizerConfig()
            cfg.feat_config.sample_rate = 16000
            cfg.feat_config.feature_dim = 80
            cfg.model_config.transducer.encoder = UnsafePointer(owned[0])
            cfg.model_config.transducer.decoder = UnsafePointer(owned[1])
            cfg.model_config.transducer.joiner = UnsafePointer(owned[2])
            cfg.model_config.tokens = UnsafePointer(owned[3])
            cfg.model_config.num_threads = threads
            cfg.model_config.provider = UnsafePointer(owned[4])
            cfg.model_config.model_type = UnsafePointer(owned[5])
            cfg.decoding_method = UnsafePointer(owned[methodIdx])
            if let hotwordsIdx, let unitIdx, let bpeIdx {
                cfg.model_config.modeling_unit = UnsafePointer(owned[unitIdx])
                cfg.model_config.bpe_vocab = UnsafePointer(owned[bpeIdx])
                cfg.max_active_paths = 4
                cfg.hotwords_file = UnsafePointer(owned[hotwordsIdx])
                cfg.hotwords_score = 1.5
            }
            return SherpaOnnxCreateOfflineRecognizer(&cfg)
        }

        if let hotwordsFilePath, let bpeVocabPath,
           let r = makeRecognizer(useHotwords: hotwordsFilePath, bpeVocab: bpeVocabPath) {
            recognizer = r
            hotwordCount = activeHotwords
        } else if let r = makeRecognizer(useHotwords: nil, bpeVocab: nil) {
            recognizer = r
            hotwordCount = 0
        } else {
            throw ProviderError(message: "could not load Parakeet from \(dir.path)")
        }
    }
    deinit { SherpaOnnxDestroyOfflineRecognizer(recognizer) }

    // MARK: - Hotword tokenization & vocabulary

    /// Writes a SentencePiece `.vocab` file derived from `tokens.txt` so `sherpa-onnx` (`modeling_unit = "bpe"`)
    /// can encode hotword phrases directly into `tokens.txt` subwords without an external `bpe.vocab` download.
    static func writeBPEVocab(from tokensURL: URL, to vocabURL: URL) -> Bool {
        guard let text = try? String(contentsOf: tokensURL, encoding: .utf8) else { return false }
        var lines: [String] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(whereSeparator: \.isWhitespace)
            guard let first = parts.first else { continue }
            let token = String(first)
            if token.isEmpty || token == "<blk>" { continue }
            let idx = parts.count > 1 ? (Int(parts[1]) ?? lines.count) : lines.count
            let score = token == "<unk>" ? 0.0 : -Double(idx) * 0.01
            lines.append(String(format: "%@ %.2f", token, score))
        }
        guard !lines.isEmpty else { return false }
        return (try? (lines.joined(separator: "\n") + "\n").write(to: vocabURL, atomically: true, encoding: .utf8)) != nil
    }

    /// Loads `tokens.txt` (first whitespace-delimited token per line), skipping `<unk>`, `<blk>`, and empty tokens.
    public static func loadVocab(from url: URL) -> Set<String> {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return parseVocab(text)
    }

    static func parseVocab(_ text: String) -> Set<String> {
        var vocab: Set<String> = []
        for line in text.split(whereSeparator: \.isNewline) {
            guard let first = line.split(whereSeparator: \.isWhitespace).first else { continue }
            let token = String(first)
            if token.isEmpty || token == "<unk>" || token == "<blk>" { continue }
            vocab.insert(token)
        }
        return vocab
    }

    /// Converts a hotword phrase (e.g. `"Antigravity"`, `"Find My"`) into space-separated SentencePiece tokens
    /// from `vocab` using greedy longest-match. Returns `nil` if any character cannot be matched.
    public static func tokenizeHotword(_ phrase: String, vocab: Set<String>) -> String? {
        let words = phrase.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return nil }
        var out: [String] = []
        for word in words {
            var chars = Array("\u{2581}" + word)
            var i = 0
            while i < chars.count {
                var matched: (token: String, length: Int)?
                for j in stride(from: chars.count, through: i + 1, by: -1) {
                    let sub = String(chars[i..<j])
                    if vocab.contains(sub) { matched = (sub, j - i); break }
                }
                if matched == nil {
                    let lower = Array(String(chars[i...]).lowercased())
                    chars.replaceSubrange(i..., with: lower)
                    for j in stride(from: chars.count, through: i + 1, by: -1) {
                        let sub = String(chars[i..<j])
                        if vocab.contains(sub) { matched = (sub, j - i); break }
                    }
                }
                guard let m = matched else { return nil }
                out.append(m.token)
                i += m.length
            }
        }
        return out.isEmpty ? nil : out.joined(separator: " ")
    }

    /// Trims, drops phrases containing `:` or un-tokenizable characters, and dedupes case-insensitively while preserving order.
    public static func filterHotwords(_ phrases: [String], vocab: Set<String>) -> [String] {
        guard !vocab.isEmpty else { return [] }
        var seen: Set<String> = []
        var out: [String] = []
        for raw in phrases {
            let phrase = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !phrase.isEmpty, !phrase.contains(":"),
                  tokenizeHotword(phrase, vocab: vocab) != nil,
                  seen.insert(phrase.lowercased()).inserted else { continue }
            out.append(phrase)
        }
        return out
    }

    /// Collects runtime hotwords: installed app names, core Daedalus terms, and (if authorized) macOS Contacts names.
    public static func defaultHotwords() -> [String] {
        var result: [String] = []
        var seen: Set<String> = []
        func add(_ raw: String) {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count > 1, seen.insert(trimmed.lowercased()).inserted else { return }
            result.append(trimmed)
        }

        for term in ["Daedalus", "Mission Control"] { add(term) }
        for app in QuickCommand.installedApps() { add(app.name) }

        if CNContactStore.authorizationStatus(for: .contacts) == .authorized {
            let store = CNContactStore()
            let keys: [CNKeyDescriptor] = [
                CNContactGivenNameKey as CNKeyDescriptor,
                CNContactFamilyNameKey as CNKeyDescriptor,
                CNContactNicknameKey as CNKeyDescriptor,
            ]
            let request = CNContactFetchRequest(keysToFetch: keys)
            var contactCount = 0
            let maxContacts = 250
            func addContact(_ raw: String) {
                guard contactCount < maxContacts else { return }
                let before = result.count
                add(raw)
                if result.count > before { contactCount += 1 }
            }
            try? store.enumerateContacts(with: request) { contact, stop in
                let given = contact.givenName.trimmingCharacters(in: .whitespacesAndNewlines)
                let family = contact.familyName.trimmingCharacters(in: .whitespacesAndNewlines)
                let nick = contact.nickname.trimmingCharacters(in: .whitespacesAndNewlines)
                addContact(given)
                addContact(family)
                addContact(nick)
                if !given.isEmpty && !family.isEmpty {
                    addContact("\(given) \(family)")
                }
                if contactCount >= maxContacts { stop.pointee = true }
            }
        }
        return result
    }

    /// Requests macOS Contacts access non-blockingly if status is `.notDetermined`.
    public static func requestContactsIfNeeded(_ onGranted: (@Sendable () -> Void)? = nil) {
        guard CNContactStore.authorizationStatus(for: .contacts) == .notDetermined else { return }
        CNContactStore().requestAccess(for: .contacts) { granted, _ in
            if granted { onGranted?() }
        }
    }

    /// 16 kHz mono float samples in, text out.
    public func transcribe(_ samples: [Float]) -> String {
        guard !samples.isEmpty else { return "" }
        lock.lock(); defer { lock.unlock() }
        guard let stream = SherpaOnnxCreateOfflineStream(recognizer) else { return "" }
        defer { SherpaOnnxDestroyOfflineStream(stream) }
        samples.withUnsafeBufferPointer { SherpaOnnxAcceptWaveformOffline(stream, 16000, $0.baseAddress, Int32($0.count)) }
        SherpaOnnxDecodeOfflineStream(recognizer, stream)
        guard let result = SherpaOnnxGetOfflineStreamResult(stream) else { return "" }
        defer { SherpaOnnxDestroyOfflineRecognizerResult(result) }
        guard let cText = result.pointee.text else { return "" }
        return Whisper.clean(String(cString: cText))
    }

    /// Downloads and unpacks the model into `defaultDir` (moved into place only when complete).
    public static func download(progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        let parent = defaultDir.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        let tmp = parent.appendingPathComponent("parakeet.tar.bz2")
        try await Download.fetch(url, to: tmp) { progress($0 * 0.95) }   // unpacking is the last 5 %
        defer { try? FileManager.default.removeItem(at: tmp) }
        let staging = parent.appendingPathComponent("parakeet-download")
        try? FileManager.default.removeItem(at: staging)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        let tar = Process()
        tar.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        tar.arguments = ["-xjf", tmp.path, "-C", staging.path, "--strip-components", "1"]
        try tar.run(); tar.waitUntilExit()
        guard tar.terminationStatus == 0,
              files.allSatisfy({ FileManager.default.fileExists(atPath: staging.appendingPathComponent($0).path) }) else {
            try? FileManager.default.removeItem(at: staging); throw ProviderError(message: "could not unpack the Parakeet model")
        }
        try? FileManager.default.removeItem(at: defaultDir)
        try FileManager.default.moveItem(at: staging, to: defaultDir)
        progress(1)
    }
}

/// Which speech engine turns your voice into text. Stored in UserDefaults ("sttEngine"), not config.json.
public enum SpeechEngine: String, CaseIterable, Sendable {
    case parakeet, apple, whisper
    public var title: String {
        switch self {
        case .parakeet: return "Parakeet (most accurate, fast)"
        case .apple: return "Apple live speech (macOS 26)"
        case .whisper: return "Whisper"
        }
    }
    public static var current: SpeechEngine {
        SpeechEngine(rawValue: UserDefaults.standard.string(forKey: "sttEngine") ?? "") ?? .parakeet
    }
}
