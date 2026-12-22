import Accelerate
import os

/// Measures how strong each band of the sound is, against the strongest it has
/// lately been.
///
/// Music carries far less in the treble than in the bass, and a player turned
/// down carries less of everything. Measured against itself, each band uses the
/// whole height of its bar either way.
struct SoundAnalyzer {
    /// Long enough to tell the two deepest bands apart.
    static let frameSize = 2048
    /// How far each frame moves on from the last: about a hundredth of a second.
    private static let hop = 512
    /// Band edges in hertz, about as far apart as they sound.
    static let edges: [Float] = [20, 81, 170, 527, 1500, 4500, 10000]

    /// The strength of each band, from 0 to 1 for a tone at full scale.
    private(set) var amplitudes = [Float](repeating: 0, count: edges.count - 1)

    /// The same against each band's recent peak, 0 to 1.
    private(set) var strengths = [Float](repeating: 0, count: edges.count - 1)

    private var peaks = [Float](repeating: 0, count: edges.count - 1)
    /// How much of a peak is left after a second: down by a decibel and a half,
    /// so a loud passage is forgotten by the next verse and not by the next beat.
    private static let peakDecay: Float = 0.84
    /// Music is squeezed into the top of its range. Pulled apart again, the bars
    /// fall between beats instead of trembling near the top.
    private static let contrast: Float = 1.5
    /// A band this far below the loudest is only what leaks over from it.
    private static let faintest: Float = 0.01
    /// Below this nothing is playing.
    private static let silence: Float = 0.0005

    private let fft: vDSP.FFT<DSPSplitComplex>
    private let window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: frameSize, isHalfWindow: false)
    private var pending: [Float] = []
    private let sampleRate: Float

    init?(sampleRate: Double) {
        guard sampleRate > 0, let fft = vDSP.FFT(
            log2n: vDSP_Length(Self.frameSize.trailingZeroBitCount), radix: .radix2, ofType: DSPSplitComplex.self
        ) else { return nil }
        self.fft = fft
        self.sampleRate = Float(sampleRate)
        pending.reserveCapacity(2 * Self.frameSize)
    }

    /// Feeds mono samples, in any number at a time.
    mutating func feed(_ samples: UnsafeBufferPointer<Float>) {
        pending.append(contentsOf: samples)

        var start = 0
        while pending.count - start >= Self.frameSize {
            analyze(Array(pending[start..<start + Self.frameSize]))
            start += Self.hop
        }
        pending.removeFirst(start)
    }

    private mutating func analyze(_ frame: [Float]) {
        let half = Self.frameSize / 2
        let windowed = vDSP.multiply(frame, window)
        var real = [Float](repeating: 0, count: half)
        var imaginary = [Float](repeating: 0, count: half)
        var power = [Float](repeating: 0, count: half)

        real.withUnsafeMutableBufferPointer { real in
            imaginary.withUnsafeMutableBufferPointer { imaginary in
                var split = DSPSplitComplex(realp: real.baseAddress!, imagp: imaginary.baseAddress!)
                windowed.withUnsafeBytes {
                    vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &split, 1, vDSP_Length(half))
                }
                fft.forward(input: split, output: &split)
                vDSP.squareMagnitudes(split, result: &power)
            }
        }

        let bin = sampleRate / Float(Self.frameSize)
        // What the transform and its window make of a tone at full scale, whose
        // power is spread over three bins.
        let scale = 4 / Float(Self.frameSize * Self.frameSize) / 1.5
        for band in amplitudes.indices {
            let first = max(1, Int((Self.edges[band] / bin).rounded()))
            let last = min(half, max(first + 1, Int((Self.edges[band + 1] / bin).rounded())))
            amplitudes[band] = first < last ? sqrt(vDSP.sum(power[first..<last]) * scale) : 0
        }

        let decay = pow(Self.peakDecay, Float(Self.hop) / sampleRate)
        for band in amplitudes.indices {
            peaks[band] = max(amplitudes[band], peaks[band] * decay)
        }
        let quietest = max((peaks.max() ?? 0) * Self.faintest, Self.silence)
        for band in amplitudes.indices {
            strengths[band] = pow(min(amplitudes[band] / max(peaks[band], quietest), 1), Self.contrast)
        }
    }
}

/// How high the bars stand for the sound.
enum BarLevels {
    /// One height, 0 to 1, for each of `count` bars. Five share the deepest two
    /// bands between them as one; six have one each.
    static func heights(for strengths: [Float], bars count: Int) -> [Double] {
        var bands = strengths
        if count < bands.count, bands.count > 1 {
            bands.replaceSubrange(0...1, with: [max(bands[0], bands[1])])
        }
        return bands.prefix(count).enumerated().map { height(of: $0.element, bar: $0.offset) }
    }

    /// A quiet sound lifts a bar nearly as far as a loud one, the way loudness is
    /// heard, and the more so toward the treble, which always carries less.
    static func height(of strength: Float, bar: Int) -> Double {
        let loudness = pow(Double(min(max(strength, 0), 1)) * 0.65, 0.65)
        let x = loudness * max(1 - 0.15 * Double(bar), 0)
        let lift = 3.8408 - 8.1824 * x + 7.7723 * x * x - 2.4307 * pow(x, 3) + 1.25 * pow(x, 4)
        return min(max(loudness * lift, 0), 1)
    }
}

/// The sound's bands, handed from the audio thread to the views.
///
/// Read on every frame rather than observed: the bars redraw on a clock of
/// their own, and publishing a hundred changes a second would redraw the island
/// with them.
public final class SoundLevels: Sendable {
    enum State: Equatable, Sendable {
        /// Nothing to go by, now or soon: the bars move on their own.
        case unheard
        /// Listening, and nothing has come yet: the bars wait at rest rather
        /// than make something up and then drop it.
        case waiting
        case heard([Float])
    }

    private let state = OSAllocatedUnfairLock(initialState: State.unheard)

    public init() {}

    func set(_ latest: State) {
        state.withLock { $0 = latest }
    }

    /// Stops waiting, unless something has been heard in the meantime.
    func giveUpWaiting() {
        state.withLock { state in
            if state == .waiting {
                state = .unheard
            }
        }
    }

    var isHeard: Bool {
        if case .heard = state.withLock({ $0 }) { return true }
        return false
    }

    /// The heights of `count` bars, or nil when the bars are on their own.
    func heights(bars count: Int) -> [Double]? {
        switch state.withLock({ $0 }) {
        case .unheard: nil
        case .waiting: [Double](repeating: 0, count: count)
        case let .heard(strengths): BarLevels.heights(for: strengths, bars: count)
        }
    }
}
