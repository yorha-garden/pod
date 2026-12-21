import CoreGraphics
import Testing
@testable import PodKit

@Suite("Swipes")
struct IslandSwipeTests {
    private let open = IslandState.expanded(.hover)
    private let collapsed = IslandState.collapsed(.event(.mediaChanged))

    /// Swipes in equal steps and returns everything that came of it, up to and
    /// including the end of the gesture.
    private func outcomes(
        _ state: IslandState,
        by step: CGSize,
        times count: Int
    ) -> [IslandSwipe.Outcome] {
        var swipe = IslandSwipe()
        var results = [swipe.handle(delta: .zero, phase: .began, state: state)]
        for _ in 0..<count {
            results.append(swipe.handle(delta: step, phase: .changed, state: state))
        }
        results.append(swipe.handle(delta: .zero, phase: .ended, state: state))
        return results
    }

    private func down(_ points: CGFloat) -> CGSize { CGSize(width: 0, height: points) }

    @Test("Down opens a closed island, once per gesture")
    func downOpens() {
        for state in [.hidden, collapsed] {
            let results = outcomes(state, by: down(4), times: 40)
            #expect(results.filter { $0 == .open }.count == 1)
            // Nothing after it took effect, not even the letting go.
            #expect(results.last == .ignored)
        }
    }

    @Test("Up closes an open or collapsed island, and does nothing to a hidden one")
    func upCloses() {
        #expect(outcomes(open, by: down(-4), times: 60).filter { $0 == .close }.count == 1)
        #expect(outcomes(collapsed, by: down(-4), times: 60).filter { $0 == .close }.count == 1)
        #expect(outcomes(.hidden, by: down(-4), times: 60).allSatisfy { $0 == .ignored })
    }

    @Test("Letting go early springs back")
    func earlyReleaseSpringsBack() {
        let results = outcomes(.hidden, by: down(2), times: 3)

        #expect(!results.contains(.open))
        #expect(results.last == .released)
    }

    @Test("Closing takes a longer swipe than opening")
    func closingTakesLonger() {
        let toOpen = outcomes(.hidden, by: down(3), times: 200).firstIndex(of: .open)
        let toClose = outcomes(open, by: down(-3), times: 200).firstIndex(of: .close)

        #expect(toOpen != nil && toClose != nil)
        #expect(toOpen ?? 0 < toClose ?? 0)
    }

    @Test("Pulling meets more resistance the further it goes")
    func resistanceGrows() {
        let travels = outcomes(open, by: down(-5), times: 6).compactMap { outcome -> CGFloat? in
            guard case let .pulled(pull) = outcome, pull != .none else { return nil }
            return abs(pull.travel)
        }
        let steps = zip(travels.dropFirst(), travels).map(-)

        #expect(steps.count > 3)
        #expect(zip(steps.dropFirst(), steps).allSatisfy { $0 < $1 })
    }

    @Test("An open island pulled down only stretches")
    func openPulledDownStretches() {
        let results = outcomes(open, by: down(5), times: 200)

        #expect(!results.contains(.open) && !results.contains(.close))
        #expect(results.last == .released)
    }

    @Test("A sideways swipe is not a pull")
    func sidewaysIsIgnored() {
        #expect(outcomes(open, by: CGSize(width: 9, height: -5), times: 60).allSatisfy { $0 == .ignored })
    }

    @Test("Turning back past the start pulls the other way, from nothing")
    func reversing() {
        var swipe = IslandSwipe()
        _ = swipe.handle(delta: down(4), phase: .began, state: open)
        let result = swipe.handle(delta: down(-8), phase: .changed, state: open)

        guard case let .pulled(pull) = result else {
            Issue.record("expected a pull")
            return
        }
        #expect(!pull.isDown)
        #expect(pull.travel == -6)
    }

    @Test("Movement without a beginning over the island is ignored")
    func strayMovementIsIgnored() {
        var swipe = IslandSwipe()

        #expect(swipe.handle(delta: down(50), phase: .changed, state: .hidden) == .ignored)
        #expect(swipe.handle(delta: .zero, phase: .ended, state: .hidden) == .ignored)
    }

    // MARK: Sideways

    private func sideways(_ points: CGFloat) -> CGSize { CGSize(width: points, height: 0) }

    private func skipping(_ state: IslandState, _ steps: [CGFloat], canSkip: Bool = true) -> [IslandSwipe.Outcome] {
        var swipe = IslandSwipe()
        _ = swipe.handle(delta: .zero, phase: .began, state: state, canSkip: canSkip)
        var results = steps.map {
            swipe.handle(delta: sideways($0), phase: .changed, state: state, canSkip: canSkip)
        }
        results.append(swipe.handle(delta: .zero, phase: .ended, state: state, canSkip: canSkip))
        return results
    }

    @Test("Sideways changes the track on letting go: left for the next, right for the one before")
    func sidewaysSkips() {
        for state in [open, collapsed] {
            let left = skipping(state, Array(repeating: -5, count: 40))
            #expect(left.last == .skip(.next))
            #expect(left.filter { $0 == .skip(.next) }.count == 1)
            #expect(skipping(state, Array(repeating: 5, count: 40)).last == .skip(.previous))
        }
    }

    @Test("A sideways swipe let go early, or eased back, changes nothing")
    func sidewaysReleased() {
        #expect(skipping(open, [-3, -3]).last == .released)
        #expect(skipping(open, Array(repeating: -5, count: 20) + [6]).last == .released)
    }

    @Test("Resting at the point of no return does not flicker")
    func armingHasSlack() {
        let results = skipping(open, Array(repeating: -5, count: 20) + [1])
        guard case let .skipping(eased) = results[results.count - 2] else {
            Issue.record("expected a pull")
            return
        }

        #expect(eased.progress < 1)
        #expect(eased.isArmed)
    }

    @Test("There is nothing to skip on a hidden island, or with no track")
    func nothingToSkip() {
        #expect(skipping(.hidden, [-9, -9, -9]).allSatisfy { $0 == .ignored })
        #expect(skipping(open, [-9, -9, -9], canSkip: false).allSatisfy { $0 == .ignored })
    }

    @Test("Turning a sideways swipe upward closes the island, and does not also skip")
    func sidewaysTurnedUp() {
        var swipe = IslandSwipe()
        _ = swipe.handle(delta: .zero, phase: .began, state: open, canSkip: true)
        for _ in 0..<10 {
            _ = swipe.handle(delta: sideways(-5), phase: .changed, state: open, canSkip: true)
        }
        var results: [IslandSwipe.Outcome] = []
        for _ in 0..<60 {
            results.append(swipe.handle(delta: down(-5), phase: .changed, state: open, canSkip: true))
        }
        results.append(swipe.handle(delta: .zero, phase: .ended, state: open, canSkip: true))

        #expect(results.contains(.close))
        #expect(!results.contains(.skip(.next)))
    }

    // MARK: How it shows

    @Test("Pushed back up, the open island shortens and its content blurs, fades and darkens")
    func pushingUpShows() {
        let effect = PullEffect.resolve(IslandPull(travel: -40, reach: 40), in: open)

        #expect(effect.heightScale == 0.85)
        #expect(effect.contentOpacity == 0.85)
        #expect(effect.contentBlur == 3)
        #expect(effect.shade == 1)
    }

    @Test("Pulled down, the closed island grows after the fingers")
    func pullingDownShows() {
        let effect = PullEffect.resolve(IslandPull(travel: 12, reach: 12), in: .hidden)

        #expect(effect.width == 12 && effect.height == 9)
        #expect(effect.heightScale == 1)
        #expect(PullEffect.resolve(.none, in: .hidden) == .none)
    }
}

@MainActor
@Suite("Swiping the island")
struct IslandControllerSwipeTests {
    private func swipe(_ controller: IslandController, by step: CGFloat, times count: Int) -> Bool {
        controller.swipe(by: .zero, phase: .began)
        return (0..<count).contains { _ in
            controller.swipe(by: CGSize(width: 0, height: step), phase: .changed)
        }
    }

    @Test("A swipe opens the island like a click, and says so")
    func swipeOpens() {
        let sink = RecordingSink()
        let controller = IslandController(sink: sink)

        #expect(swipe(controller, by: 4, times: 40))
        #expect(controller.state == .expanded(.hover))
        #expect(controller.pull == .none)
        #expect(sink.posted.last?.message == "Pod expanded")

        // The rest of the same gesture does not pull on the open island.
        controller.swipe(by: CGSize(width: 0, height: -200), phase: .changed)
        #expect(controller.state.isExpanded)
        #expect(controller.pull == .none)

        #expect(swipe(controller, by: -4, times: 60))
        #expect(controller.state == .hidden)
    }

    @Test("A swipe let go early changes nothing")
    func earlyRelease() {
        let controller = IslandController(sink: RecordingSink())

        #expect(!swipe(controller, by: 2, times: 3))
        #expect(controller.pull != .none)

        controller.swipe(by: .zero, phase: .ended)
        #expect(controller.pull == .none)
        #expect(controller.state == .hidden)
    }

    @Test("An island that closes mid-swipe drops the pull")
    func closingDropsThePull() {
        let controller = IslandController(sink: RecordingSink())
        controller.present(.expanded(.hover))
        _ = swipe(controller, by: -2, times: 3)
        #expect(controller.pull != .none)

        controller.dismiss()

        #expect(controller.pull == .none)
        #expect(!controller.swipe(by: CGSize(width: 0, height: 100), phase: .changed))
        #expect(controller.state == .hidden)
    }

    @Test("A sideways swipe taps once when it is far enough, then skips once and says so")
    func swipeSkips() {
        let sink = RecordingSink()
        let controller = IslandController(sink: sink)
        var skipped: [MediaCommand] = []
        controller.onSkip = { skipped.append($0) }
        controller.present(.expanded(.hover))

        controller.swipe(by: .zero, phase: .began, canSkip: true)
        let taps = (0..<40).filter { _ in
            controller.swipe(by: CGSize(width: -5, height: 0), phase: .changed, canSkip: true)
        }
        #expect(taps.count == 1)
        #expect(skipped.isEmpty)

        controller.swipe(by: .zero, phase: .ended, canSkip: true)
        #expect(skipped == [.next])
        #expect(!controller.skip.isPulling)
        #expect(controller.state.isExpanded)
        #expect(sink.posted.last?.message == "Next track")
    }

    @Test("News brings a closed island out, and leaves an open one open")
    func newsKeepsTheIslandOpen() {
        let sink = RecordingSink()
        let controller = IslandController(sink: sink)

        controller.notify(.mediaChanged, announcing: Announcement("Playing, City Ruins"))
        #expect(controller.state == .collapsed(.event(.mediaChanged)))

        controller.present(.expanded(.keyboard))
        controller.notify(.mediaChanged, announcing: Announcement("Playing, Peaceful Sleep"))
        #expect(controller.state == .expanded(.keyboard))
        #expect(sink.posted.map(\.message) == ["Playing, City Ruins", "Playing, Peaceful Sleep"])
    }

    @Test("Under Reduce Motion the island does not follow the fingers")
    func reduceMotionHoldsStill() {
        let reduced = IslandStyle.resolve(for: AccessibilityPreferences(reduceMotion: true)).motion
        let pull = IslandPull(travel: 6, reach: 12)

        #expect(!reduced.allowsGeometryMorph)
        #expect(reduced.pullSpring(for: pull, in: .hidden) == nil)
        #expect(reduced.skipSpring(for: .none) == nil)
    }
}
