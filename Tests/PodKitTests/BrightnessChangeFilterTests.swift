import Testing
@testable import PodKit

@Suite("Telling the user's brightness changes from the sensor's")
struct BrightnessChangeFilterTests {
    @Test("A key press counts, however long after the last change")
    func keyPress() {
        var filter = BrightnessChangeFilter(value: 0.5, at: 0)
        let up = filter.isDeliberate(0.5625, at: 900)
        let down = filter.isDeliberate(0.5, at: 1800)
        #expect(up && down)
    }

    @Test("The light sensor drifting the brightness does not")
    func drift() {
        var filter = BrightnessChangeFilter(value: 0.3, at: 0)
        // A third of the range over five seconds, sixty times a second.
        let counted = (1...300).filter { step in
            filter.isDeliberate(0.3 + Double(step) * 0.0011, at: Double(step) / 60)
        }
        #expect(counted.isEmpty)
    }

    @Test("Dragging a slider counts, down to its slow last points")
    func slider() {
        var filter = BrightnessChangeFilter(value: 0.3, at: 0)
        var time = 0.0
        var value = 0.3
        var results: [Bool] = []
        for step in [Double](repeating: 0.01, count: 20) + [Double](repeating: 0.001, count: 5) {
            time += 1 / 60
            value += step
            results.append(filter.isDeliberate(value, at: time))
        }
        #expect(results.last == true)
        #expect(results.filter { !$0 }.count <= 3)
    }

    @Test("Being told the same brightness again is not a change")
    func repeats() {
        var filter = BrightnessChangeFilter(value: 0.5, at: 0)
        let first = filter.isDeliberate(0.5, at: 1)
        let second = filter.isDeliberate(0.5, at: 1.1)
        #expect(!first && !second)
    }
}
