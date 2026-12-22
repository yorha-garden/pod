import Foundation
import Testing
@testable import PodKit

/// The same numbers every run.
private struct Repeatable: RandomNumberGenerator {
    var state: UInt64 = 42

    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state ^ (state >> 29)
    }
}

@Suite("Bars that follow the sound")
struct SoundLevelsTests {
    private let rate = 48000.0

    private func tone(_ hertz: Double, amplitude: Double = 0.5, seconds: Double = 0.5) -> [Float] {
        (0..<Int(rate * seconds)).map { Float(amplitude * sin(2 * .pi * hertz * Double($0) / rate)) }
    }

    private func amplitudes(after samples: [[Float]]) throws -> [Float] {
        try analyze(samples).amplitudes
    }

    /// In the uneven pieces the audio system hands over.
    private func analyze(_ samples: [[Float]]) throws -> SoundAnalyzer {
        var analyzer = try #require(SoundAnalyzer(sampleRate: rate))
        for part in samples {
            for start in stride(from: 0, to: part.count, by: 470) {
                part[start..<min(start + 470, part.count)].withUnsafeBufferPointer { analyzer.feed($0) }
            }
        }
        return analyzer
    }

    @Test("A tone is about as strong as it is, and mostly in the band of its pitch", arguments: [
        (50.0, 0), (125, 1), (300, 2), (900, 3), (2500, 4), (7000, 5),
    ])
    func pitch(hertz: Double, band: Int) throws {
        let bands = try amplitudes(after: [tone(hertz, amplitude: 0.5)])
        // The deepest bands are a few steps of the analysis wide, so a tone in
        // one of them shows a little in the next.
        #expect(abs(bands[band] - 0.5) < 0.1)
        #expect(bands.enumerated().filter { $0.offset != band }.allSatisfy { $0.element < 0.25 })
    }

    @Test("Silence rests every band")
    func silence() throws {
        let bands = try amplitudes(after: [tone(250), [Float](repeating: 0, count: Int(rate))])
        #expect(bands.allSatisfy { $0 < 0.0001 })
    }

    @Test("A player turned down moves the bars as much as one turned up")
    func strengthIsRelative() throws {
        let loud = try analyze([tone(300, amplitude: 0.9)]).strengths
        let quiet = try analyze([tone(300, amplitude: 0.02)]).strengths
        #expect(loud[2] > 0.95)
        #expect(abs(loud[2] - quiet[2]) < 0.02)
    }

    @Test("A drop in the sound drops the bar, and silence rests it")
    func strengthFollows() throws {
        let dropped = try analyze([tone(300), tone(300, amplitude: 0.05)]).strengths
        #expect(dropped[2] > 0.01 && dropped[2] < 0.2)
        #expect(try analyze([tone(300), [Float](repeating: 0, count: Int(rate))]).strengths[2] < 0.001)
    }

    @Test("A louder sound lifts a bar further, and a quiet one still well off the floor")
    func heightFollowsLoudness() {
        let heights = [0, 0.01, 0.05, 0.2, 0.5].map { BarLevels.height(of: $0, bar: 0) }
        #expect(heights == heights.sorted())
        #expect(heights[0] == 0)
        #expect(heights[2] > 0.25)
        #expect(heights[4] < 1)
    }

    @Test("The same sound lifts a treble bar further than a bass one")
    func trebleIsLifted() {
        #expect(BarLevels.height(of: 0.05, bar: 4) > BarLevels.height(of: 0.05, bar: 0))
    }

    @Test("Five bars share the two deepest bands, six have one each")
    func fiveAndSix() {
        let bands: [Float] = [0.3, 0.4, 0.1, 0.1, 0.1, 0.1]
        let five = BarLevels.heights(for: bands, bars: 5)
        let six = BarLevels.heights(for: bands, bars: 6)

        #expect(five.count == 5 && six.count == 6)
        #expect(five[0] == BarLevels.height(of: 0.4, bar: 0))
        #expect(five[1] == BarLevels.height(of: 0.1, bar: 1))
    }

    @Test("While Pod waits for the first sound the bars rest; they never make something up first")
    func waiting() {
        let sound = SoundLevels()
        #expect(sound.heights(bars: 5) == nil)

        sound.set(.waiting)
        #expect(sound.heights(bars: 5) == [0, 0, 0, 0, 0])

        sound.giveUpWaiting()
        #expect(sound.heights(bars: 5) == nil)
    }

    @Test("Once something is heard, giving up on the wait changes nothing")
    func heard() {
        let sound = SoundLevels()
        sound.set(.waiting)
        sound.set(.heard([1, 1, 1, 1, 1, 1]))
        sound.giveUpWaiting()
        #expect(sound.isHeard)
        #expect(sound.heights(bars: 5)?.allSatisfy { $0 > 0.9 } == true)
    }

    @Test("Music with a beat keeps every bar around the middle and uses its whole height")
    func looksLikeMusic() throws {
        // Pink noise, as strong per octave as music is, pulsing twice a second
        // and more briefly the higher it goes.
        var random = Repeatable()
        var rows = [Float](repeating: 0, count: 12)
        let samples = (0..<Int(rate * 8)).map { index -> Float in
            let row = (index + 1).trailingZeroBitCount
            if row < rows.count { rows[row] = Float.random(in: -1...1, using: &random) }
            let beat = Float(index % Int(rate / 2)) / Float(rate)
            return rows.reduce(0, +) * 0.03 * (0.08 + exp(-beat * 9))
        }
        var analyzer = try #require(SoundAnalyzer(sampleRate: rate))
        var seen: [[Double]] = []
        for start in stride(from: 0, to: samples.count - 512, by: 512) {
            samples[start..<start + 512].withUnsafeBufferPointer { analyzer.feed($0) }
            if start > Int(rate) { seen.append(BarLevels.heights(for: analyzer.strengths, bars: 5)) }
        }
        for bar in 0..<5 {
            let heights = seen.map { $0[bar] }.sorted()
            let median = heights[heights.count / 2]
            #expect(median > 0.3 && median < 0.8, "bar \(bar): \(median)")
            #expect(heights.last! > 0.9)
            #expect(heights.first! < median - 0.1)
        }
    }
}
