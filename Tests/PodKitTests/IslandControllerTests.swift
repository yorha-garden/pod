import Combine
import Testing
@testable import PodKit

@MainActor
@Suite("Island controller")
struct IslandControllerTests {
    @Test("An incidental presentation dismisses itself")
    func incidentalPresentationExpires() async throws {
        let controller = IslandController(policy: DismissPolicy(base: 0.05), sink: RecordingSink())

        controller.present(.collapsed(.event(.mediaChanged)))
        #expect(controller.state.isVisible)

        try await Task.sleep(for: .milliseconds(250))

        #expect(controller.state == .hidden)
    }

    @Test("Keyboard focus cancels a dismiss already in flight")
    func focusCancelsPendingDismiss() async throws {
        let controller = IslandController(policy: DismissPolicy(base: 0.05), sink: RecordingSink())

        controller.present(.expanded(.event(.mediaChanged)))
        controller.setKeyboardFocus(true)

        try await Task.sleep(for: .milliseconds(250))

        #expect(controller.state.isVisible)
    }

    @Test("A keyboard summon is never taken away on a timer")
    func keyboardSummonPersists() async throws {
        let controller = IslandController(policy: DismissPolicy(base: 0.05), sink: RecordingSink())

        controller.present(.expanded(.keyboard))

        try await Task.sleep(for: .milliseconds(250))

        #expect(controller.state.isVisible)
    }

    @Test("Turning on a screen reader extends the timeout already running")
    func preferenceChangeExtendsTheTimeoutInFlight() async throws {
        let controller = IslandController(
            policy: DismissPolicy(base: 0.1, assistiveMultiplier: 6),
            sink: RecordingSink()
        )

        controller.present(.collapsed(.event(.mediaChanged)))
        controller.updatePreferences(AccessibilityPreferences(screenReaderActive: true))

        // Past the original 0.1s deadline, well inside the extended 0.6s one.
        try await Task.sleep(for: .milliseconds(300))

        #expect(controller.state.isVisible)
    }

    @Test("Each step records which way the island went, for the view to move it by")
    func transitionsAreRecorded() {
        let controller = IslandController(sink: RecordingSink())

        controller.present(.collapsed(.event(.mediaChanged)))
        #expect(controller.transition == IslandTransition(from: .hidden, to: .collapsed(.event(.mediaChanged))))
        #expect(controller.transition.direction == .growing)

        controller.expandFromClick()
        #expect(controller.transition.direction == .growing)

        controller.dismiss()
        #expect(controller.transition == IslandTransition(from: .expanded(.hover), to: .hidden))
        #expect(controller.transition.direction == .shrinking)
    }

    @Test("Pressing the island only records the press; the release is what opens it")
    func pressAloneDoesNotExpand() {
        let controller = IslandController(sink: RecordingSink())
        controller.hasRestingTarget = true

        controller.setPressed(true)
        #expect(controller.isPressed)
        #expect(controller.state == .hidden)

        controller.setPressed(false)
        controller.expandFromClick()
        #expect(!controller.isPressed)
        #expect(controller.state.isExpanded)
    }

    @Test("A held click holds off the hover that was about to open the island")
    func pressHoldsOffHoverIntent() async throws {
        let controller = IslandController(sink: RecordingSink())
        controller.hasRestingTarget = true
        controller.expandsOnHover = true
        controller.hoverIntentDelay = 0.05

        controller.setPointerInside(true)
        controller.setPressed(true)

        try await Task.sleep(for: .milliseconds(200))
        #expect(controller.state == .hidden)

        controller.setPressed(false)
        controller.expandFromClick()
        #expect(controller.state.isExpanded)
    }

    @Test("A repeated announcement is not spoken twice while the island stays up")
    func repeatedAnnouncementIsCoalesced() {
        let sink = RecordingSink()
        let controller = IslandController(
            policy: DismissPolicy(userPreference: .never),
            sink: sink
        )
        let announcement = Announcement("Now playing, Weight of the World")

        controller.present(.collapsed(.event(.mediaChanged)), announcing: announcement)
        controller.present(.expanded(.hover), announcing: announcement)

        #expect(sink.posted.count == 1)
    }

    @Test("Dismissing drops the keyboard focus flag")
    func dismissClearsFocus() {
        let controller = IslandController(sink: RecordingSink())

        controller.present(.expanded(.keyboard))
        controller.setKeyboardFocus(true)
        controller.dismiss()

        #expect(controller.state == .hidden)
        #expect(!controller.hasKeyboardFocus)
    }

    @Test("Style tracks the accessibility preferences")
    func styleTracksPreferences() {
        let controller = IslandController(sink: RecordingSink())
        #expect(controller.style.motion.allowsGeometryMorph)

        controller.updatePreferences(AccessibilityPreferences(reduceMotion: true))

        #expect(!controller.style.motion.allowsGeometryMorph)
    }

    @Test("By default resting the pointer only lifts the island; a click opens it")
    func hoverDoesNotOpenByDefault() async throws {
        let controller = IslandController(policy: DismissPolicy(userPreference: .never), sink: RecordingSink())
        controller.hoverIntentDelay = 0.05
        #expect(!controller.expandsOnHover)

        controller.present(.collapsed(.event(.mediaChanged)))
        controller.setPointerInside(true)

        try await Task.sleep(for: .milliseconds(250))
        #expect(controller.state == .collapsed(.event(.mediaChanged)))
        #expect(controller.hasPointerInside)

        controller.expandFromClick()
        #expect(controller.state.isExpanded)
    }

    @Test("With hover-to-open on, resting the pointer expands it after the intent delay")
    func hoverExpandsAfterIntent() async throws {
        let controller = IslandController(policy: DismissPolicy(userPreference: .never), sink: RecordingSink())
        controller.expandsOnHover = true
        controller.hoverIntentDelay = 0.05

        controller.present(.collapsed(.event(.mediaChanged)))
        controller.setPointerInside(true)
        #expect(!controller.state.isExpanded)

        try await Task.sleep(for: .milliseconds(250))

        #expect(controller.state == .expanded(.hover))
    }

    @Test("Passing over the island does not expand it")
    func passingOverDoesNotExpand() async throws {
        let controller = IslandController(policy: DismissPolicy(userPreference: .never), sink: RecordingSink())
        controller.expandsOnHover = true
        controller.hoverIntentDelay = 0.05

        controller.present(.collapsed(.event(.mediaChanged)))
        controller.setPointerInside(true)
        controller.setPointerInside(false)

        try await Task.sleep(for: .milliseconds(250))

        #expect(controller.state == .collapsed(.event(.mediaChanged)))
    }

    @Test("The pointer holds an expanded island open past its timeout")
    func pointerHoldsPastTimeout() async throws {
        let controller = IslandController(policy: DismissPolicy(base: 0.05), sink: RecordingSink())

        controller.present(.expanded(.hover))
        controller.setPointerInside(true)

        try await Task.sleep(for: .milliseconds(250))

        #expect(controller.state.isVisible)
    }

    @Test("The pointer leaving closes an island it opened, at once")
    func leavingClosesWhatThePointerOpened() {
        let controller = IslandController(sink: RecordingSink())

        controller.setPointerInside(true)
        controller.expandFromClick()
        controller.setPointerInside(false)

        #expect(controller.state == .hidden)
        #expect(!controller.transition.isQuick)
    }

    @Test("The pointer leaving does not close what the keyboard summoned or holds")
    func leavingSparesTheKeyboard() {
        let summoned = IslandController(sink: RecordingSink())
        summoned.present(.expanded(.keyboard))
        summoned.setPointerInside(true)
        summoned.setPointerInside(false)
        #expect(summoned.state == .expanded(.keyboard))

        let focused = IslandController(sink: RecordingSink())
        focused.setPointerInside(true)
        focused.expandFromClick()
        focused.setKeyboardFocus(true)
        focused.setPointerInside(false)
        #expect(focused.state == .expanded(.hover))
    }

    @Test("With a screen reader or a chosen timeout, leaving only restarts the clock")
    func leavingKeepsTheClockWhereItMatters() {
        let assisted = IslandController(
            preferences: AccessibilityPreferences(screenReaderActive: true),
            sink: RecordingSink()
        )
        let pinned = IslandController(policy: DismissPolicy(userPreference: .never), sink: RecordingSink())

        for controller in [assisted, pinned] {
            controller.setPointerInside(true)
            controller.expandFromClick()
            controller.setPointerInside(false)
            #expect(controller.state.isExpanded)
        }
    }

    @Test("Losing the pointer while a quick close is being published does not restart the close")
    func leavingDuringACloseKeepsItsPace() {
        let controller = IslandController(sink: RecordingSink())
        controller.setPointerInside(true)
        controller.expandFromClick()

        // The app layer drops the pointer as soon as it hears the island is
        // going, which is before the controller's own state has changed.
        var published: [IslandState] = []
        let subscription = controller.$state.dropFirst().sink { state in
            published.append(state)
            controller.setPointerInside(false)
        }
        controller.dismiss(quickly: true)
        subscription.cancel()

        #expect(published == [.hidden])
        #expect(controller.transition.isQuick)
    }

    @Test("Leaving an island an event brought out restarts its timeout")
    func leavingRestartsTheTimeout() async throws {
        let controller = IslandController(policy: DismissPolicy(base: 0.05), sink: RecordingSink())

        controller.present(.collapsed(.event(.mediaChanged)))
        controller.setPointerInside(true)
        controller.setPointerInside(false)
        #expect(controller.state.isVisible)

        try await Task.sleep(for: .milliseconds(250))

        #expect(controller.state == .hidden)
    }

    @Test("A click expands at once, from hidden, and says so")
    func clickExpandsImmediately() {
        let sink = RecordingSink()
        let controller = IslandController(sink: sink)

        controller.expandFromClick()

        #expect(controller.state == .expanded(.hover))
        #expect(sink.posted.last?.message == "Pod expanded")
    }

    @Test("An explicit dismiss outranks a hover that was about to expand")
    func dismissCancelsHoverIntent() async throws {
        let controller = IslandController(policy: DismissPolicy(userPreference: .never), sink: RecordingSink())
        controller.expandsOnHover = true
        controller.hoverIntentDelay = 0.05

        controller.present(.collapsed(.event(.mediaChanged)))
        controller.setPointerInside(true)
        controller.dismiss()

        try await Task.sleep(for: .milliseconds(250))

        #expect(controller.state == .hidden)
    }
}
