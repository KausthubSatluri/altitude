import Accelerate
import AVFoundation
import CoreAudio
import Foundation
import ScreenCaptureKit

// MARK: - Hearing you over your Mac's own sound

/// Subtracts what the Mac is playing from what the microphone hears. Given the exact audio sent to the speakers, it
/// keeps learning how that sounds by the time it reaches the mic (speaker, room, delay) and removes it, leaving you.
/// A partitioned frequency-domain Kalman filter, then a mild suppressor for what the filter can't model.
public final class EchoCanceller {
    public static let block = 256            // 16 ms at 16 kHz
    static let size = 512, bins = 257
    private let parts: Int
    private let fwd: OpaquePointer, inv: OpaquePointer
    private var xr: [[Float]], xi: [[Float]]  // reference spectra, newest first
    private var hr: [[Float]], hi: [[Float]]  // the learned echo path
    private var p: [[Float]]                  // how unsure each coefficient is
    private var lastRef = [Float](repeating: 0, count: block)
    private var psdE = [Float](repeating: 1e-2, count: bins)
    private var smE = [Float](repeating: 0, count: bins), smY = [Float](repeating: 0, count: bins)
    private var prevOut = [Float](repeating: 0, count: block), prevEcho = [Float](repeating: 0, count: block)
    private var overlap = [Float](repeating: 0, count: block)
    private let window: [Float]
    /// How much of the estimated echo is assumed to be left over after subtraction (power), and the lowest gain.
    /// Gentle on purpose: suppressing harder also distorts your voice, which then matches you less and is misheard.
    public var leak: Float = 0.03
    public var floor: Float = 0.2

    /// `tail`: seconds of echo modelled, delay included.
    public init(tail: Double = 0.24) {
        parts = max(1, Int((tail * 16000 / Double(Self.block)).rounded(.up)))
        fwd = vDSP_DFT_zop_CreateSetup(nil, vDSP_Length(Self.size), .FORWARD)!
        inv = vDSP_DFT_zop_CreateSetup(nil, vDSP_Length(Self.size), .INVERSE)!
        let z = [[Float]](repeating: [Float](repeating: 0, count: Self.bins), count: parts)
        xr = z; xi = z; hr = z; hi = z
        p = [[Float]](repeating: [Float](repeating: 1, count: Self.bins), count: parts)
        window = (0..<Self.size).map { sin(.pi * (Float($0) + 0.5) / Float(Self.size)) }
    }
    deinit { vDSP_DFT_DestroySetup(fwd); vDSP_DFT_DestroySetup(inv) }

    private func spectrum(_ x: [Float]) -> ([Float], [Float]) {
        let zero = [Float](repeating: 0, count: Self.size)
        var r = zero, i = zero
        vDSP_DFT_Execute(fwd, x, zero, &r, &i)
        return (Array(r[0..<Self.bins]), Array(i[0..<Self.bins]))
    }
    private func signal(_ r: [Float], _ i: [Float]) -> [Float] {
        var fr = r + [Float](repeating: 0, count: Self.size - Self.bins), fi = i + [Float](repeating: 0, count: Self.size - Self.bins)
        for k in 1..<(Self.size / 2) { fr[Self.size - k] = r[k]; fi[Self.size - k] = -i[k] }
        var out = [Float](repeating: 0, count: Self.size), im = out
        vDSP_DFT_Execute(inv, fr, fi, &out, &im)
        let s = 1 / Float(Self.size)
        for k in out.indices { out[k] *= s }
        return out
    }

    /// One block of mic and of what was playing at that time. Returns the cleaned mic, one block late.
    public func process(mic: [Float], ref: [Float]) -> [Float] {
        let n = Self.block, K = Self.bins
        let (nr, ni) = spectrum(lastRef + ref)
        lastRef = ref
        xr.removeLast(); xi.removeLast(); xr.insert(nr, at: 0); xi.insert(ni, at: 0)
        var yr = [Float](repeating: 0, count: K), yi = yr
        for q in 0..<parts {
            for k in 0..<K {
                yr[k] += hr[q][k] * xr[q][k] - hi[q][k] * xi[q][k]
                yi[k] += hr[q][k] * xi[q][k] + hi[q][k] * xr[q][k]
            }
        }
        let echo = Array(signal(yr, yi)[n...])
        var e = mic
        for k in 0..<n { e[k] -= echo[k] }
        let quiet = [Float](repeating: 0, count: n)
        let (er, ei) = spectrum(quiet + e)

        // Learn, but only while something is playing.
        if ref.contains(where: { abs($0) > 1e-5 }) || xr.contains(where: { $0[8] != 0 }) {
            let a2: Float = 0.998
            var d = [Float](repeating: 0, count: K)
            for k in 0..<K { psdE[k] = 0.85 * psdE[k] + 0.15 * (er[k] * er[k] + ei[k] * ei[k]); d[k] = 2 * psdE[k] + 1e-6 }
            for q in 0..<parts { for k in 0..<K { d[k] += p[q][k] * (xr[q][k] * xr[q][k] + xi[q][k] * xi[q][k]) } }
            for q in 0..<parts {
                var gr = [Float](repeating: 0, count: K), gi = gr
                for k in 0..<K {
                    let mu = p[q][k] / d[k]
                    gr[k] = mu * (xr[q][k] * er[k] + xi[q][k] * ei[k])
                    gi[k] = mu * (xr[q][k] * ei[k] - xi[q][k] * er[k])
                    let used = mu * (xr[q][k] * xr[q][k] + xi[q][k] * xi[q][k])
                    p[q][k] *= max(0, 1 - 0.5 * used)
                }
                var g = signal(gr, gi)
                for k in n..<Self.size { g[k] = 0 }
                let (cr, ci) = spectrum(g)
                for k in 0..<K {
                    hr[q][k] += cr[k]; hi[q][k] += ci[k]
                    p[q][k] = a2 * p[q][k] + (1 - a2) * (hr[q][k] * hr[q][k] + hi[q][k] * hi[q][k]) + 1e-8
                }
            }
        }

        // Suppress what's left where the predicted echo is stronger than what remains.
        var we = prevOut + e, wy = prevEcho + echo
        prevOut = e; prevEcho = echo
        for k in 0..<Self.size { we[k] *= window[k]; wy[k] *= window[k] }
        var (or, oi) = spectrum(we)
        let (sr, si) = spectrum(wy)
        for k in 0..<K {
            smE[k] = 0.5 * smE[k] + 0.5 * (or[k] * or[k] + oi[k] * oi[k])
            smY[k] = 0.5 * smY[k] + 0.5 * (sr[k] * sr[k] + si[k] * si[k])
            let g = max(floor, 1 - leak * smY[k] / (smE[k] + 1e-9))
            or[k] *= g; oi[k] *= g
        }
        let t = signal(or, oi)
        var out = [Float](repeating: 0, count: n)
        for k in 0..<n { out[k] = overlap[k] + t[k] * window[k]; overlap[k] = t[n + k] * window[n + k] }
        return out
    }
}

/// Audio laid out on the Mac's clock, so two captures of the same moment can be lined up.
struct AudioTimeline {
    private(set) var start = 0.0
    private(set) var samples: [Float] = []
    var end: Double { start + Double(samples.count) / 16000 }

    mutating func append(_ s: [Float], at time: Double) {
        // Small timestamp jitter is ignored: the stream is continuous. A real gap starts over.
        if samples.isEmpty || abs(time - end) > 0.04 { start = time; samples = [] }
        samples += s
        if samples.count > 16000 * 6 { let cut = samples.count - 16000 * 3; samples.removeFirst(cut); start += Double(cut) / 16000 }
    }
    /// Samples from `time` on; silence where there's nothing. nil while the end hasn't arrived yet.
    func read(_ time: Double, _ n: Int) -> [Float]? {
        let i = Int(((time - start) * 16000).rounded())
        guard !samples.isEmpty, i + n <= samples.count else { return nil }
        return (i..<(i + n)).map { $0 >= 0 ? samples[$0] : 0 }
    }
    mutating func clear() { samples = [] }
}

/// What the Mac is playing (every app but Altitude), as 16 kHz mono. Uses the Screen Recording permission Altitude
/// already has. Nothing is stored.
public final class SystemAudio: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    public var onAudio: (@Sendable ([Float], Double) -> Void)?
    public var onStop: (@Sendable (String) -> Void)?
    private var stream: SCStream?
    private let queue = DispatchQueue(label: "altitude.system-audio", qos: .userInitiated)

    public func start() async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first else { throw ProviderError(message: "no display") }
        let cfg = SCStreamConfiguration()
        cfg.width = 2; cfg.height = 2
        cfg.minimumFrameInterval = CMTime(value: 10, timescale: 1)   // only the sound is wanted
        cfg.capturesAudio = true; cfg.excludesCurrentProcessAudio = false
        cfg.sampleRate = 16000; cfg.channelCount = 1
        let s = SCStream(filter: SCContentFilter(display: display, excludingWindows: []), configuration: cfg, delegate: self)
        try s.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
        try await s.startCapture()
        stream = s
    }
    public func stop() { let s = stream; stream = nil; Task { try? await s?.stopCapture() } }

    public func stream(_ stream: SCStream, didStopWithError error: Error) { self.stream = nil; onStop?(error.localizedDescription) }

    public func stream(_ stream: SCStream, didOutputSampleBuffer b: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, b.isValid, b.numSamples > 0 else { return }
        let t = CMSampleBufferGetPresentationTimeStamp(b).seconds
        try? b.withAudioBufferList { list, _ in
            guard let first = list.first, let d = first.mData else { return }
            let n = Int(first.mDataByteSize) / MemoryLayout<Float>.size
            self.onAudio?(Array(UnsafeBufferPointer(start: d.assumingMemoryBound(to: Float.self), count: n)), t)
        }
    }

    /// Whether any app is sending sound to the current output device.
    public static var somethingPlaying: Bool {
        var dev = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &dev) == noErr else { return false }
        var on = UInt32(0); size = 4
        a.mSelector = kAudioDevicePropertyDeviceIsRunningSomewhere
        return AudioObjectGetPropertyData(dev, &a, 0, nil, &size, &on) == noErr && on != 0
    }
}

/// Lines the microphone up with the Mac's own sound and passes the cleaned mic on.
public final class EchoRemover {
    /// The reference is read this much ahead of the mic, so timestamp error can't make the echo arrive "before" its sound.
    static let lead = 0.04
    static let patience = 0.35   // how long the mic waits for the matching sound
    private var mic = AudioTimeline(), ref = AudioTimeline()
    private var at: Double?
    private var canceller = EchoCanceller()

    private var rawE: [Float] = [], cleanE: [Float] = []   // energy per block, before and after, last ~30 s
    private var heardBlocks = 0

    public init() {}

    /// Once the Mac's sound has been learned: how much of the last `n` samples' sound is left after removing it (0–1,
    /// loud moments only). Near 0: it was the Mac. High: someone in the room is talking over it. nil: can't tell.
    public func roomShare(last n: Int) -> Float? {
        guard heardBlocks > 190 else { return nil }   // ~3 s of sound to learn from
        let k = max(1, n / EchoCanceller.block)
        var raw: Float = 0, clean: Float = 0
        for (r, c) in zip(rawE.suffix(k), cleanE.suffix(k)) where c > 0.01 * 0.01 { raw += r; clean += c }
        return raw > 0 ? min(1, clean / raw) : 0
    }

    public func playing(_ s: [Float], at t: Double) { ref.append(s, at: t) }

    /// Nothing is playing any more: hands back mic audio still waiting for its match. What was learned is kept.
    public func pause() -> [Float] {
        defer { mic.clear(); ref.clear(); at = nil }
        guard let at else { return [] }
        return Array(mic.samples.dropFirst(max(0, Int(((at - mic.start) * 16000).rounded()))))
    }

    /// Mic samples in (time of the first one), cleaned samples out.
    public func clean(_ s: [Float], at t: Double) -> [Float] {
        let before = mic.start, had = !mic.samples.isEmpty
        mic.append(s, at: t)
        if !had || at == nil || (mic.samples.count == s.count && mic.start != before) { at = mic.start }
        var out: [Float] = []
        let n = EchoCanceller.block, step = Double(n) / 16000
        while let now = at, let m = mic.read(now, n) {
            var r = ref.read(now + Self.lead, n)
            if r == nil {
                if mic.end - now < Self.patience { break }
                r = [Float](repeating: 0, count: n)
            }
            let c = canceller.process(mic: m, ref: r!)
            if c.allSatisfy({ $0.isFinite }) { out += c } else { out += m; canceller = EchoCanceller() }   // never lose the mic
            at = now + step
            func energy(_ x: [Float]) -> Float { x.reduce(0) { $0 + $1 * $1 } / Float(n) }
            if energy(r!) > 1e-7 { heardBlocks += 1 }
            rawE.append(energy(m)); cleanE.append(energy(Array(out.suffix(n))))
            if rawE.count > 4000 { rawE.removeFirst(2000); cleanE.removeFirst(2000) }
        }
        return out
    }
}
