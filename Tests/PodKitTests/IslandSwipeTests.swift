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

    @Test("Under Reduce Motion the island does not follow the fingers")
    func reduceMotionHoldsStill() {
        let reduced = IslandStyle.resolve(for: AccessibilityPreferences(reduceMotion: true)).motion
        let pull = IslandPull(travel: 6, reach: 12)

        #expect(!reduced.allowsGeometryMorph)
        #expect(reduced.pullSpring(for: pull, in: .hidden) == nil)
    }
}
