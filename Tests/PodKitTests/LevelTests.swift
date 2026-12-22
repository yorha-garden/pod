import Foundation
import Testing
@testable import PodKit

@Suite("Levels")
struct LevelReadingTests {
    @Test("A volume shows as a bare figure and is spoken in full")
    func describesVolume() {
        let reading = LevelReading(.volume(isMuted: false), fraction: 0.5625)

        #expect(reading.value == "56")
        #expect(reading.fill == 0.56)
        #expect(reading.accessibilityDescription == "Volume 56 percent")
    }

    @Test("Muted empties the bar, crosses out the symbol and says so, whatever level is behind it")
    func muted() {
        let reading = LevelReading(.volume(isMuted: true), fraction: 0.8)

        #expect(reading.fill == 0)
        #expect(reading.value == "0")
        #expect(reading.symbolName == "speaker.slash.fill")
        #expect(reading.accessibilityDescription == "Volume muted")
    }

    @Test("Brightness is named and spoken the same way")
    func describesBrightness() {
        let reading = LevelReading(.brightness, fraction: 0.4375)

        #expect(reading.value == "44")
        #expect(reading.accessibilityDescription == "Brightness 44 percent")
    }

    @Test("A reading outside its range is held to it")
    func clamps() {
        #expect(LevelReading(.volume(isMuted: false), fraction: 1.2).percent == 100)
        #expect(LevelReading(.volume(isMuted: false), fraction: -0.1).percent == 0)
    }
}

@MainActor
@Suite("Showing a level")
struct IslandLevelTests {
    private let sink = RecordingSink()

    private func makeController(glance: TimeInterval = 0.05) -> IslandController {
        let controller = IslandController(policy: DismissPolicy(base: 10, glance: glance, peek: 0.05, idle: 0.05), sink: sink)
        controller.levelSettleDelay = 0.05
        return controller
    }

    private func volume(_ percent: Int) -> LevelReading {
        LevelReading(.volume(isMuted: false), fraction: Double(percent) / 100)
    }

    @Test("A level brings the island out for a glance, and takes it away again")
    func bringsTheIslandOut() async throws {
        let controller = makeController()
        controller.showLevel(volume(40))

        #expect(controller.state == .collapsed(.event(.volumeChanged)))
        #expect(controller.level == volume(40))

        try await Task.sleep(for: .milliseconds(300))
        #expect(controller.state == .hidden)
        #expect(controller.level == nil)
    }

    @Test("Changing the brightness straight after the volume shows the brightness")
    func oneLevelAfterAnother() {
        let controller = makeController()
        controller.showLevel(volume(40))
        controller.showLevel(LevelReading(.brightness, fraction: 0.5))

        #expect(controller.state == .collapsed(.event(.brightnessChanged)))
        #expect(controller.level?.kind == .brightness)
    }

    @Test("A level interrupts a warning, and gives it back; an open island only lends it a row")
    func leavesTheIslandAsItWas() async throws {
        let controller = makeController()

        for state in [IslandState.collapsed(.event(.batteryLow)), .expanded(.keyboard)] {
            controller.present(state)
            controller.showLevel(volume(40))
            #expect(controller.state.isExpanded == state.isExpanded)
            #expect(controller.level == volume(40))

            try await Task.sleep(for: .milliseconds(300))
            #expect(controller.state == state)
            #expect(controller.level == nil)
        }
    }

    @Test("Between the music and a level the island draws back into the housing, both ways")
    func handsOverThroughTheHousing() async throws {
        let controller = makeController(glance: 0.3)
        controller.hasRestingTarget = true
        controller.setMusic(isPlaying: true)

        controller.showLevel(volume(40))
        #expect(controller.state == .hidden)
        // Neither half bounces.
        let motion = controller.style.motion
        #expect(motion.motion(for: controller.transition) == .spring(MorphTiming.standard.notice))
        #expect(!MorphTiming.standard.notice.overshoots)
        // A second press on the way does not start it over.
        controller.showLevel(volume(50))

        try await Task.sleep(for: .milliseconds(400))
        #expect(controller.state == .collapsed(.event(.volumeChanged)))
        #expect(controller.level == volume(50))
        #expect(motion.motion(for: controller.transition) == .spring(MorphTiming.standard.notice))

        try await Task.sleep(for: .milliseconds(900))
        #expect(controller.state == .collapsed(.nowPlaying))
        #expect(controller.level == nil)
    }

    @Test("Opening the island on a level does not leave the level there for good")
    func openingOnALevel() async throws {
        let controller = makeController()
        controller.showLevel(volume(40))
        controller.expandFromClick()
        #expect(controller.level == volume(40))

        try await Task.sleep(for: .milliseconds(300))
        #expect(controller.state.isExpanded)
        #expect(controller.level == nil)
    }

    @Test("Holding a volume key is spoken once, where it ends up")
    func speaksOnceSettled() async throws {
        let controller = makeController(glance: 1)
        for percent in stride(from: 10, through: 60, by: 10) {
            controller.showLevel(volume(percent))
        }
        #expect(sink.posted.isEmpty)

        try await Task.sleep(for: .milliseconds(300))
        #expect(sink.posted.map(\.message) == ["Volume 60 percent"])
    }

    @Test("A level gets a glance, lengthened for assistive use like any other timeout")
    func glanceIsLengthened() {
        let policy = DismissPolicy(base: 4, glance: 2, assistiveMultiplier: 3)
        func outcome(_ preferences: AccessibilityPreferences) -> DismissPolicy.Outcome {
            policy.outcome(reason: .event(.volumeChanged), hasKeyboardFocus: false, preferences: preferences)
        }
        var assistive = AccessibilityPreferences.standard
        assistive.screenReaderActive = true

        #expect(outcome(.standard) == .dismiss(after: 2))
        #expect(outcome(assistive) == .dismiss(after: 6))
    }
}
