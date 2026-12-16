import AVFoundation
import Foundation
import Speech

// MARK: - Live speech to text (Apple on-device SpeechAnalyzer, macOS 26+)

/// Transcribes while you talk, so the text is ready when you stop: ending a turn costs ~0.1 s instead of a
/// full Whisper pass. The Listener still decides when a turn starts and ends (its voice detection); this only
/// turns the audio of one turn into text. Everything stays on this Mac.
public protocol LiveTranscriber: AnyObject, Sendable {
    /// Live text for the current turn (display, and the "sounds unfinished" end-of-turn check).
    var onPartial: (@Sendable (String) -> Void)? { get set }
    /// A turn starts: open a fresh recognition session.
    func begin()
    /// 16 kHz mono float samples of the current turn.
    func append(_ samples: [Float])
    /// The turn ended: finish recognition and return the text, waiting at most `timeout` seconds ("" on failure).
    func finish(timeout: Double) -> String
    /// The turn was thrown away (Esc, mute): stop without a result.
    func cancel()
}

public enum AppleSpeech {
    /// A ready transcriber when this Mac has Apple's on-device English speech model installed, else nil.
    /// Never downloads anything: without the model, Altitude keeps using Whisper.
    public static func make(language: String = "en-US") async -> LiveTranscriber? {
        guard #available(macOS 26, *) else { return nil }
        return await AppleLiveTranscriber.make(language: language)
    }
}

@available(macOS 26, *)
final class AppleLiveTranscriber: LiveTranscriber, @unchecked Sendable {
    var onPartial: (@Sendable (String) -> Void)?

    private let locale: Locale
    private let target: AVAudioFormat
    private let source = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
    private let lock = NSLock()
    private var session: Session?

    /// One turn: its own analyzer, input stream and accumulated text.
    private final class Session: @unchecked Sendable {
        let analyzer: SpeechAnalyzer
        let input: AsyncStream<AnalyzerInput>.Continuation
        let converter: AVAudioConverter
        var reader: Task<Void, Never>?
        var started: Task<Void, Never>?
        let lock = NSLock()
        var finals = ""
        var volatile = ""
        var failed = false
        var text: String { lock.lock(); defer { lock.unlock() }; return (finals + volatile).trimmingCharacters(in: .whitespacesAndNewlines) }
        var didFail: Bool { lock.lock(); defer { lock.unlock() }; return failed }
        func markFailed() { lock.lock(); failed = true; lock.unlock() }
        /// Adds a recognizer result; returns the turn's text so far.
        func record(_ t: String, final: Bool) -> String {
            lock.lock(); defer { lock.unlock() }
            if final { finals += t; volatile = "" } else { volatile = t }
            return (finals + volatile).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        init(analyzer: SpeechAnalyzer, input: AsyncStream<AnalyzerInput>.Continuation, converter: AVAudioConverter) {
            self.analyzer = analyzer; self.input = input; self.converter = converter
        }
    }

    private init(locale: Locale, target: AVAudioFormat) { self.locale = locale; self.target = target }

    static func make(language: String) async -> AppleLiveTranscriber? {
        guard SpeechTranscriber.isAvailable,
              let supported = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: language)),
              await SpeechTranscriber.installedLocales.contains(where: { $0.identifier == supported.identifier })
        else { return nil }
        let probe = SpeechTranscriber(locale: supported, preset: .progressiveTranscription)
        guard let target = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [probe]) else { return nil }
        return AppleLiveTranscriber(locale: supported, target: target)
    }

    func begin() {
        cancel()
        guard let converter = AVAudioConverter(from: source, to: target) else { return }
        let module = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        let analyzer = SpeechAnalyzer(modules: [module])
        let (stream, input) = AsyncStream<AnalyzerInput>.makeStream()
        let s = Session(analyzer: analyzer, input: input, converter: converter)
        let partial = onPartial
        s.reader = Task {
            do {
                for try await r in module.results {
                    let now = s.record(String(r.text.characters), final: r.isFinal)
                    if !now.isEmpty { partial?(now) }
                }
            } catch { s.markFailed() }
        }
        s.started = Task {
            do { try await analyzer.start(inputSequence: stream) } catch { s.markFailed() }
        }
        lock.lock(); session = s; lock.unlock()
    }

    func append(_ samples: [Float]) {
        lock.lock(); let s = session; lock.unlock()
        guard let s, !samples.isEmpty,
              let buf = AVAudioPCMBuffer(pcmFormat: source, frameCapacity: AVAudioFrameCount(samples.count)),
              let ch = buf.floatChannelData?[0] else { return }
        buf.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { ch.update(from: $0.baseAddress!, count: samples.count) }
        let cap = AVAudioFrameCount(Double(samples.count) * target.sampleRate / 16000) + 64
        guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: cap) else { return }
        var fed = false
        s.converter.convert(to: out, error: nil) { _, status in
            if fed { status.pointee = .noDataNow; return nil }
            fed = true; status.pointee = .haveData; return buf
        }
        if out.frameLength > 0 { s.input.yield(AnalyzerInput(buffer: out)) }
    }

    func finish(timeout: Double) -> String {
        lock.lock(); let s = session; session = nil; lock.unlock()
        guard let s else { return "" }
        s.input.finish()
        let done = DispatchSemaphore(value: 0)
        Task {
            await s.started?.value
            try? await s.analyzer.finalizeAndFinishThroughEndOfInput()
            await s.reader?.value
            done.signal()
        }
        if done.wait(timeout: .now() + timeout) == .timedOut {
            // Too slow: use what was heard so far rather than make you wait.
            Task { await s.analyzer.cancelAndFinishNow() }
        }
        return s.didFail && s.text.isEmpty ? "" : s.text
    }

    func cancel() {
        lock.lock(); let s = session; session = nil; lock.unlock()
        guard let s else { return }
        s.input.finish()
        s.reader?.cancel()
        Task { await s.analyzer.cancelAndFinishNow() }
    }
}
