import CSherpa
import Foundation

// MARK: - Only your voice (speaker check via sherpa-onnx, in-process, on this Mac)

/// Learns what your voice sounds like from a few sentences, then tells your speech apart from anything else the
/// microphone hears: a video playing, music, a TV, other people. A turn that isn't you is dropped before it's
/// transcribed or acted on. About 30 ms per turn.
public final class VoicePrint: @unchecked Sendable {
    private let extractor: OpaquePointer
    private let lock = NSLock()
    public let dim: Int

    public static let megabytes = 30
    public static let url = URL(string: "https://github.com/k2-fsa/sherpa-onnx/releases/download/speaker-recongition-models/3dspeaker_speech_campplus_sv_en_voxceleb_16k.onnx")!
    public static var modelFile: URL { Paths.models.appendingPathComponent("speaker/campplus_en.onnx") }
    public static var installed: Bool { FileManager.default.fileExists(atPath: modelFile.path) }
    /// Your enrolled voice: the average of the setup sentences' embeddings.
    public static var profileFile: URL { Paths.support.appendingPathComponent("voiceprint.json") }
    /// How close a turn must be to your voice (cosine similarity). Same speaker is usually 0.5–0.8, others under 0.3.
    public static var threshold: Float = 0.38
    /// Turns shorter than this carry too little voice to judge; they're let through ("stop", "yes").
    public static let minSeconds = 0.9
    public static let setupSentences = [
        "Open my calendar and tell me what's next today.",
        "Find a good video to watch while I eat lunch.",
        "Close this tab and go back to my messages, please.",
    ]

    public init(model: URL = VoicePrint.modelFile) throws {
        guard FileManager.default.fileExists(atPath: model.path) else { throw ProviderError(message: "the voice check model is missing") }
        let path = strdup(model.path), cpu = strdup("cpu")
        defer { free(path); free(cpu) }
        var cfg = SherpaOnnxSpeakerEmbeddingExtractorConfig()
        cfg.model = UnsafePointer(path); cfg.num_threads = 2; cfg.provider = UnsafePointer(cpu)
        guard let e = SherpaOnnxCreateSpeakerEmbeddingExtractor(&cfg) else { throw ProviderError(message: "could not load the voice check model") }
        extractor = e
        dim = Int(SherpaOnnxSpeakerEmbeddingExtractorDim(e))
    }
    deinit { SherpaOnnxDestroySpeakerEmbeddingExtractor(extractor) }

    /// 16 kHz mono samples in, a unit-length voice embedding out (nil if too little audio).
    public func embed(_ samples: [Float]) -> [Float]? {
        guard samples.count > 8000 else { return nil }
        lock.lock(); defer { lock.unlock() }
        guard let s = SherpaOnnxSpeakerEmbeddingExtractorCreateStream(extractor) else { return nil }
        defer { SherpaOnnxDestroyOnlineStream(s) }
        samples.withUnsafeBufferPointer { SherpaOnnxOnlineStreamAcceptWaveform(s, 16000, $0.baseAddress, Int32($0.count)) }
        SherpaOnnxOnlineStreamInputFinished(s)
        guard SherpaOnnxSpeakerEmbeddingExtractorIsReady(extractor, s) != 0,
              let v = SherpaOnnxSpeakerEmbeddingExtractorComputeEmbedding(extractor, s) else { return nil }
        defer { SherpaOnnxSpeakerEmbeddingExtractorDestroyEmbedding(v) }
        return Self.normalized(Array(UnsafeBufferPointer(start: v, count: dim)))
    }

    /// Only the parts with voice in them: pauses make a short command look less like you.
    public static func voiced(_ s: [Float]) -> [Float] {
        let f = 320   // 20 ms
        let e = stride(from: 0, to: s.count - f + 1, by: f).map { i in s[i..<(i + f)].reduce(0) { $0 + $1 * $1 } / Float(f) }
        guard let top = e.sorted().dropLast(e.count / 20).last else { return s }
        let cut = max(top * 0.003, 0.003 * 0.003)   // 25 dB under the loud parts
        var out: [Float] = []; out.reserveCapacity(s.count)
        for i in e.indices where e[max(0, i - 3)...min(e.count - 1, i + 3)].contains(where: { $0 > cut }) { out += s[(i * f)..<((i + 1) * f)] }
        return out
    }

    /// What to do with a finished turn. `share`: how much of it came from the room rather than the Mac (nil: unknown or
    /// nothing playing). `known`: the words are a plain command Altitude knows, like "stop" or "open Spotify".
    public static func accepts(_ sim: Float, share: Float?, known: Bool) -> Bool {
        if sim >= threshold - 0.08 { return true }                       // a whole turn is judged a little more gently
        if let share, share > 0.15, sim >= threshold - 0.26 { return true }   // not the Mac, and not clearly someone else
        return known && sim >= threshold - 0.18
    }
    /// Below this it's clearly not you, whatever the circumstances.
    public static var reject: Float { max(0.1, threshold - 0.26) }

    public static func normalized(_ v: [Float]) -> [Float] {
        let n = sqrt(v.reduce(0) { $0 + $1 * $1 })
        return n > 0 ? v.map { $0 / n } : v
    }

    public static func similarity(_ a: [Float], _ b: [Float]) -> Float {
        guard a.count == b.count, !a.isEmpty else { return 0 }
        return zip(a, b).reduce(0) { $0 + $1.0 * $1.1 }
    }

    /// The average of several embeddings of your voice.
    public static func profile(from embeddings: [[Float]]) -> [Float]? {
        guard let first = embeddings.first else { return nil }
        var sum = [Float](repeating: 0, count: first.count)
        for e in embeddings where e.count == sum.count { for i in sum.indices { sum[i] += e[i] } }
        return normalized(sum)
    }

    public static func loadProfile() -> [Float]? {
        guard let d = try? Data(contentsOf: profileFile), let v = try? JSONDecoder().decode([Float].self, from: d), !v.isEmpty else { return nil }
        return v
    }
    public static func saveProfile(_ v: [Float]) { try? JSONEncoder().encode(v).write(to: profileFile, options: .atomic) }
    public static func clearProfile() { try? FileManager.default.removeItem(at: profileFile) }

    public static func download(progress: @escaping @Sendable (Double) -> Void) async throws {
        try FileManager.default.createDirectory(at: modelFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try await Download.fetch(url, to: modelFile, progress: progress)
    }
}
