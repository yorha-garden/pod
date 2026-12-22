import Foundation
import Testing
@testable import PodKit

@Suite("Bars that follow the sound")
struct SoundLevelsTests {
    private let rate = 48000.0

    private func tone(_ hertz: Double, amplitude: Double = 0.5, seconds: Double = 0.5) -> [Float] {
        (0..<Int(rate * seconds)).map { Float(amplitude * sin(2 * .pi * hertz * Double($0) / rate)) }
    }

    /// In the uneven pieces the audio system hands over.
    private func amplitudes(after samples: [[Float]]) throws -> [Float] {
        var analyzer = try #require(SoundAnalyzer(sampleRate: rate))
        for part in samples {
            for start in stride(from: 0, to: part.count, by: 470) {
                part[start..<min(start + 470, part.count)].withUnsafeBufferPointer { analyzer.feed($0) }
            }
        }
        return analyzer.amplitudes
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
        #expect(abs(five[0] - BarLevels.height(of: 0.5, bar: 0)) < 0.001)
        #expect(five[1] == BarLevels.height(of: 0.1, bar: 1))
    }

    @Test("Until something is heard the bars are on their own")
    func nothingHeard() {
        let sound = SoundLevels()
        #expect(sound.heights(bars: 5) == nil)
        sound.set([0, 0, 0, 0, 0, 0])
        #expect(sound.heights(bars: 5) == [0, 0, 0, 0, 0])
        sound.set(nil)
        #expect(sound.heights(bars: 5) == nil)
    }
}
