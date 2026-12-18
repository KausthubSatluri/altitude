import CSherpa
import Foundation

// MARK: - Speech to text (NVIDIA Parakeet TDT 0.6B v2 via sherpa-onnx, in-process, on this Mac)

/// Local SkyDive: Parakeet is fast to load and very accurate for English. A few-second command decodes in a
/// fraction of the time Whisper Turbo needs, so it is cheap enough to also drive the live transcript.
/// Runs through the sherpa-onnx runtime Daedalus already ships for Kokoro: no new dependency.
public final class Parakeet: @unchecked Sendable {
    private let recognizer: OpaquePointer
    private let lock = NSLock()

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
                threads: Int32 = Int32(ProcessInfo.processInfo.environment["ALTITUDE_STT_THREADS"] ?? "") ?? 4) throws {
        guard Parakeet.runtimeAvailable else { throw ProviderError(message: "speech runtime unavailable on this Mac") }
        let owned = Parakeet.files.map { strdup(dir.appendingPathComponent($0).path) }
            + [strdup("cpu"), strdup("nemo_transducer"), strdup("greedy_search")]
        defer { owned.forEach { free($0) } }
        guard Parakeet.files.allSatisfy({ FileManager.default.fileExists(atPath: dir.appendingPathComponent($0).path) }) else {
            throw ProviderError(message: "the Parakeet speech model is missing in \(dir.path)")
        }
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
        cfg.decoding_method = UnsafePointer(owned[6])
        guard let r = SherpaOnnxCreateOfflineRecognizer(&cfg) else {
            throw ProviderError(message: "could not load Parakeet from \(dir.path)")
        }
        recognizer = r
    }
    deinit { SherpaOnnxDestroyOfflineRecognizer(recognizer) }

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
