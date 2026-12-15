import AVFoundation
import CSherpa
import CWhisper
import Foundation

// MARK: - Speech to text (whisper.cpp, English-only model, in-process, Metal)

public final class Whisper: @unchecked Sendable {
    private let ctx: OpaquePointer
    private let lock = NSLock()

    public init(model: URL, gpu: Bool = ProcessInfo.processInfo.environment["ALTITUDE_STT_GPU"] == "1") throws {
        whisper_log_set({ _, _, _ in }, nil)  // keep stderr quiet
        var cp = whisper_context_default_params()
        cp.use_gpu = gpu
        cp.flash_attn = true
        guard let c = whisper_init_from_file_with_params(model.path, cp) else {
            throw ProviderError(message: "the speech model \(model.lastPathComponent) is missing or damaged. Reinstall Altitude, or put it in \(Paths.models.path)")
        }
        ctx = c
    }
    deinit { whisper_free(ctx) }

    /// 16 kHz mono float samples in, text out.
    public func transcribe(_ samples: [Float]) -> String {
        lock.lock(); defer { lock.unlock() }
        var p = whisper_full_default_params(WHISPER_SAMPLING_GREEDY)
        p.n_threads = Int32(min(4, ProcessInfo.processInfo.activeProcessorCount))
        p.no_timestamps = true
        p.single_segment = true
        p.no_context = true
        p.suppress_blank = true
        p.print_progress = false; p.print_realtime = false; p.print_special = false; p.print_timestamps = false
        let rc: Int32 = "en".withCString { lang in
            p.language = lang
            return samples.withUnsafeBufferPointer { whisper_full(ctx, p, $0.baseAddress, Int32($0.count)) }
        }
        guard rc == 0 else { return "" }
        var text = ""
        for i in 0..<whisper_full_n_segments(ctx) { text += String(cString: whisper_full_get_segment_text(ctx, i)) }
        return Self.clean(text)
    }

    public static func clean(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        // Whisper's non-speech hallucinations on silence/noise.
        for junk in ["[BLANK_AUDIO]", "(silence)", "[ Silence ]", "[Music]", "(music)", "[MUSIC]", "(wind blowing)"] { t = t.replacingOccurrences(of: junk, with: "") }
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        return ["you", "thank you.", "thanks for watching!", "."].contains(t.lowercased()) ? "" : t
    }

    /// A model you downloaded wins; otherwise the base.en model bundled in Altitude.app.
    public static func modelURL(_ name: String) -> URL {
        let local = Paths.models.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: local.path) { return local }
        return Bundle.main.url(forResource: "ggml-base.en-q5_1", withExtension: "bin") ?? local
    }
}

/// Microphone capture with a simple energy VAD. Each finished utterance (a pause of `silence` s) is transcribed and
/// delivered right away, so the agent can start on the first clause while the user keeps talking.
public final class Listener: @unchecked Sendable {
    public var onText: (@Sendable (String) -> Void)?
    public var onLevel: (@Sendable (Float) -> Void)?
    public var onSpeaking: (@Sendable (Bool) -> Void)?
    public private(set) var muted = false
    public var silence: Double = 0.55

    private let engine = AVAudioEngine()
    private let whisper: Whisper
    private let queue = DispatchQueue(label: "altitude.stt")
    private var converter: AVAudioConverter?
    private let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
    private var segment: [Float] = []
    private var speaking = false
    private var quietSamples = 0
    private var noiseFloor: Float = 0.004
    public private(set) var running = false

    public init(whisper: Whisper) { self.whisper = whisper }

    public static func requestPermission(_ done: @escaping @Sendable (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .audio, completionHandler: done)
    }

    public func start() throws {
        guard !running else { return }
        // Without an input device the tap below raises an Objective-C exception, which Swift can't catch.
        guard AVCaptureDevice.default(for: .audio) != nil else { throw ProviderError(message: "no microphone found. Connect one, or click Altitude to type") }
        let input = engine.inputNode
        let fmt = input.outputFormat(forBus: 0)
        guard fmt.sampleRate > 0, fmt.channelCount > 0 else { throw ProviderError(message: "the microphone isn't available. Click Altitude to type") }
        converter = AVAudioConverter(from: fmt, to: target)
        input.installTap(onBus: 0, bufferSize: 1600, format: fmt) { [weak self] buf, _ in self?.ingest(buf) }
        engine.prepare()
        try engine.start()
        running = true
    }

    public func stop() {
        guard running else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        running = false
        queue.async { self.segment = []; self.speaking = false }
    }

    public func setMuted(_ m: Bool) { muted = m; if m { queue.async { self.segment = []; self.speaking = false } } }

    private func ingest(_ buf: AVAudioPCMBuffer) {
        guard let converter else { return }
        let cap = AVAudioFrameCount(Double(buf.frameLength) * 16000 / buf.format.sampleRate) + 32
        guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: cap) else { return }
        var fed = false
        converter.convert(to: out, error: nil) { _, status in
            if fed { status.pointee = .noDataNow; return nil }
            fed = true; status.pointee = .haveData; return buf
        }
        guard let ch = out.floatChannelData?[0] else { return }
        let samples = Array(UnsafeBufferPointer(start: ch, count: Int(out.frameLength)))
        queue.async { self.process(samples) }
    }

    func process(_ samples: [Float]) {
        guard !muted, !samples.isEmpty else { return }
        let rms = sqrt(samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count))
        onLevel?(min(1, rms * 12))
        let threshold = max(0.012, noiseFloor * 3.5)
        if rms > threshold {
            if !speaking { speaking = true; onSpeaking?(true) }
            quietSamples = 0
        } else {
            noiseFloor = noiseFloor * 0.97 + rms * 0.03
            if speaking { quietSamples += samples.count }
        }
        if speaking {
            segment += samples
            let ended = Double(quietSamples) / 16000 >= silence
            if ended || segment.count > 16000 * 15 {
                let audio = segment
                segment = []; speaking = false; quietSamples = 0
                onSpeaking?(false)
                if audio.count > 16000 * 3 / 10 {
                    let text = whisper.transcribe(audio)
                    if !text.isEmpty { onText?(text) }
                }
            }
        } else {
            // Keep ~0.25 s of pre-roll so the first syllable isn't clipped.
            segment = Array((segment + samples).suffix(4000))
        }
    }
}

// MARK: - Text to speech (Kokoro via sherpa-onnx, in-process)

public final class Kokoro: @unchecked Sendable {
    private let tts: OpaquePointer
    public let sampleRate: Int

    public init(dir: URL = Kokoro.defaultDir,
                threads: Int32 = Int32(ProcessInfo.processInfo.environment["ALTITUDE_TTS_THREADS"] ?? "") ?? 4,
                provider: String = ProcessInfo.processInfo.environment["ALTITUDE_TTS_PROVIDER"] ?? "cpu") throws {
        let path = { (p: String) -> UnsafeMutablePointer<CChar>? in
            let url = dir.appendingPathComponent(p)
            return FileManager.default.fileExists(atPath: url.path) ? strdup(url.path) : nil   // lexicon/dict are optional
        }
        let owned = [path("model.int8.onnx"), path("voices.bin"), path("tokens.txt"), path("espeak-ng-data"),
                     path("dict"), path("lexicon-us-en.txt"), strdup(provider), strdup("en-us")]
        defer { owned.forEach { free($0) } }
        guard Kokoro.runtimeAvailable else { throw ProviderError(message: "speech runtime unavailable on this Mac") }
        guard owned[0] != nil, owned[1] != nil, owned[2] != nil else { throw ProviderError(message: "Kokoro model missing in \(dir.path)") }
        var cfg = SherpaOnnxOfflineTtsConfig()
        cfg.model.kokoro.model = UnsafePointer(owned[0]); cfg.model.kokoro.voices = UnsafePointer(owned[1])
        cfg.model.kokoro.tokens = UnsafePointer(owned[2]); cfg.model.kokoro.data_dir = UnsafePointer(owned[3])
        cfg.model.kokoro.dict_dir = UnsafePointer(owned[4]); cfg.model.kokoro.lexicon = UnsafePointer(owned[5])
        if owned[5] != nil { cfg.model.kokoro.lang = UnsafePointer(owned[7]) }
        cfg.model.kokoro.length_scale = 1.0
        cfg.model.num_threads = threads
        cfg.model.provider = UnsafePointer(owned[6])
        cfg.max_num_sentences = 1
        guard let t = SherpaOnnxCreateOfflineTts(&cfg) else { throw ProviderError(message: "could not load Kokoro from \(dir.path)") }
        tts = t
        sampleRate = Int(SherpaOnnxOfflineTtsSampleRate(t))
    }

    public static var installed: Bool { FileManager.default.fileExists(atPath: defaultDir.appendingPathComponent("model.int8.onnx").path) }

    /// Downloads and unpacks the Kokoro voice (sherpa-onnx release) into `defaultDir`.
    public static func download(from url: URL = URL(string: "https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/kokoro-int8-multi-lang-v1_1.tar.bz2")!) async throws {
        let (tmp, response) = try await URLSession.shared.download(from: url)
        defer { try? FileManager.default.removeItem(at: tmp) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw ProviderError(message: "voice download failed (\((response as? HTTPURLResponse)?.statusCode ?? 0))") }
        let parent = defaultDir.deletingLastPathComponent()
        let staging = parent.appendingPathComponent("kokoro-download")
        try? FileManager.default.removeItem(at: staging)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        let tar = Process()
        tar.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        tar.arguments = ["-xjf", tmp.path, "-C", staging.path, "--strip-components", "1"]
        try tar.run(); tar.waitUntilExit()
        guard tar.terminationStatus == 0, FileManager.default.fileExists(atPath: staging.appendingPathComponent("model.int8.onnx").path) else {
            try? FileManager.default.removeItem(at: staging); throw ProviderError(message: "could not unpack the voice")
        }
        try? FileManager.default.removeItem(at: defaultDir)
        try FileManager.default.moveItem(at: staging, to: defaultDir)
    }

    public static var defaultDir: URL {
        if let d = ProcessInfo.processInfo.environment["ALTITUDE_TTS_DIR"] { return URL(fileURLWithPath: d) }
        return Paths.models.appendingPathComponent("kokoro")
    }
    deinit { SherpaOnnxDestroyOfflineTts(tts) }

    /// The sherpa/onnxruntime dylibs are weak-linked; this is false if dyld couldn't load them.
    public static let runtimeAvailable = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "SherpaOnnxCreateOfflineTts") != nil

    public func synthesize(_ text: String, voice: Int32 = 0, speed: Float = 1.1) -> [Float] {
        guard let audio = SherpaOnnxOfflineTtsGenerate(tts, text, voice, speed) else { return [] }
        defer { SherpaOnnxDestroyOfflineTtsGeneratedAudio(audio) }
        return Array(UnsafeBufferPointer(start: audio.pointee.samples, count: Int(audio.pointee.n)))
    }
}

/// Speaks status updates without ever blocking the caller. While one line is being synthesized, newer lines
/// replace older queued ones, so speech never lags far behind what the agent is doing.
public final class Speaker: @unchecked Sendable {
    public var voice: Int32 = 0
    public var speed: Float = 1.15
    public var enabled = true
    public var onLatency: (@Sendable (Double) -> Void)?
    public var onError: (@Sendable (String) -> Void)?
    private var loadError: String?

    private let queue = DispatchQueue(label: "altitude.tts", qos: .userInitiated)
    private let lock = NSLock()
    private var pending: (String, Date)?
    private var busy = false
    private var kokoro: Kokoro?
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var format: AVAudioFormat?
    private var lastUse = Date()

    public init() {}

    public func say(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard enabled, !t.isEmpty else { return }
        let start: Bool = lock.withLock { pending = (t, Date()); if busy { return false }; busy = true; return true }
        if start { queue.async { self.drain() } }
    }

    public func stop() {
        lock.withLock { pending = nil }
        player.stop()
    }

    /// Releases the TTS model (~150 MB).
    public func unload() { queue.async { self.kokoro = nil } }

    public func warm() { queue.async { _ = self.loadIfNeeded() } }

    private func loadIfNeeded() -> Kokoro? {
        if kokoro == nil {
            do { kokoro = try Kokoro() } catch { loadError = "\(error)" }
        }
        return kokoro
    }

    private func drain() {
        while true {
            guard let (text, asked) = lock.withLock({ () -> (String, Date)? in
                guard let p = pending else { busy = false; return nil }
                pending = nil; return p
            }) else { return }
            guard let k = loadIfNeeded() else { lock.withLock { busy = false }; onError?(loadError ?? "speech unavailable"); return }
            let samples = k.synthesize(text, voice: voice, speed: speed)
            lastUse = Date()
            play(samples, rate: k.sampleRate)
            onLatency?(Date().timeIntervalSince(asked))
        }
    }

    private func play(_ samples: [Float], rate: Int) {
        guard !samples.isEmpty else { return }
        if format == nil {
            format = AVAudioFormat(standardFormatWithSampleRate: Double(rate), channels: 1)
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
        }
        guard let format, let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)) else { return }
        buf.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { buf.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
        if !engine.isRunning { try? engine.start() }
        player.stop()  // newest status wins
        player.scheduleBuffer(buf)
        player.play()
    }
}
