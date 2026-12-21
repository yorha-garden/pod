import Testing
@testable import PodKit

@Suite("Island style resolution")
struct IslandStyleTests {
    @Test("Default preferences keep the morph and the material")
    func defaultPreferences() {
        let style = IslandStyle.resolve(for: .standard)

        #expect(style.motion.allowsGeometryMorph)
        #expect(style.background == .material)
        #expect(style.borderWidth == 0)
    }

    @Test("Reduce Motion replaces the morph with a fade in place")
    func reduceMotion() {
        let style = IslandStyle.resolve(for: AccessibilityPreferences(reduceMotion: true))

        #expect(!style.motion.allowsGeometryMorph)
        #expect(style.motion == .crossFade(duration: 0.12))
    }

    @Test("Reduce Transparency makes the surface opaque")
    func reduceTransparency() {
        let style = IslandStyle.resolve(for: AccessibilityPreferences(reduceTransparency: true))

        #expect(style.background == .opaque)
    }

    @Test("Increase Contrast adds a border and drops the blur")
    func increaseContrast() {
        let style = IslandStyle.resolve(for: AccessibilityPreferences(increaseContrast: true))

        // A blur hands the wallpaper control of the text's contrast, so
        // Increase Contrast has to imply an opaque fill, not just a border.
        #expect(style.background == .opaque)
        #expect(style.borderWidth == 2)
    }

    @Test("Opening springs out with a bounce, closing settles without one")
    func openingAndClosingSprings() {
        let motion = IslandStyle.resolve(for: .standard).motion

        let opening = motion.motion(for: IslandTransition(from: .collapsed(.hover), to: .expanded(.hover)))
        let closing = motion.motion(for: IslandTransition(from: .expanded(.hover), to: .hidden))

        #expect(opening == .spring(.bounce(duration: 0.44, bounce: 0.375)))
        #expect(closing == .spring(.response(0.4, dampingFraction: 1)))
        guard case let .spring(open) = opening, case let .spring(close) = closing else {
            Issue.record("expected springs")
            return
        }
        #expect(open.overshoots)
        // The island must never bounce past the housing it returns into.
        #expect(!close.overshoots)
    }

    @Test("Growing out of the housing uses the opening spring")
    func appearingGrowsOutOfTheHousing() {
        let motion = IslandStyle.resolve(for: .standard).motion

        #expect(motion.motion(for: IslandTransition(from: .hidden, to: .collapsed(.event(.mediaChanged))))
            == .spring(MorphTiming.standard.open))
    }

    @Test("Changing content without changing size settles without overshoot")
    func holdingStepsSettle() {
        let motion = IslandStyle.resolve(for: .standard).motion
        let step = IslandTransition(from: .collapsed(.event(.mediaChanged)), to: .collapsed(.event(.batteryLow)))

        #expect(step.direction == .holding)
        #expect(motion.motion(for: step) == .spring(MorphTiming.standard.settle))
        #expect(!MorphTiming.standard.settle.overshoots)
    }

    @Test("Reduce Motion fades every transition in place and drops the hover lift",
          arguments: [
              IslandTransition(from: .hidden, to: .collapsed(.hover)),
              IslandTransition(from: .collapsed(.hover), to: .expanded(.hover)),
              IslandTransition(from: .expanded(.keyboard), to: .hidden),
              IslandTransition(from: .collapsed(.hover), to: .collapsed(.keyboard)),
          ])
    func reduceMotionFadesEverything(transition: IslandTransition) {
        let motion = IslandStyle.resolve(for: AccessibilityPreferences(reduceMotion: true)).motion

        #expect(motion.motion(for: transition) == .fade(duration: 0.12))
        #expect(motion.hoverLift(lifting: true) == nil)
        #expect(motion.hoverLift(lifting: false) == nil)
    }

    @Test("A click elsewhere sends the island away faster, still without a bounce")
    func quickClose() {
        let motion = IslandStyle.resolve(for: .standard).motion
        let step = IslandTransition(from: .expanded(.hover), to: .hidden, isQuick: true)

        #expect(motion.motion(for: step) == .spring(.response(0.25, dampingFraction: 1)))
    }

    @Test("A held click dips the lifted island 8 by 5 points, on a soft spring")
    func pressDip() {
        let motion = IslandStyle.resolve(for: .standard).motion

        #expect(HoverLift.outset(lifted: true, pressed: false) == .standard)
        #expect(HoverLift.outset(lifted: true, pressed: true) == HoverLift(width: 6, height: 1))
        #expect(HoverLift.standard.width - HoverLift.pressed.width == 8)
        #expect(HoverLift.standard.height - HoverLift.pressed.height == 5)
        #expect(HoverLift.outset(lifted: false, pressed: true) == .none)

        #expect(motion.pressDip == .bounce(duration: 0.6, bounce: 0.35))
    }

    @Test("Reduce Motion drops the dip as well as the lift")
    func reduceMotionDropsTheDip() {
        let motion = IslandStyle.resolve(for: AccessibilityPreferences(reduceMotion: true)).motion

        #expect(motion.pressDip == nil)
    }

    @Test("The blur behind the island goes before the island has closed")
    func backdropFade() {
        let motion = IslandStyle.resolve(for: .standard).motion
        let reduced = IslandStyle.resolve(for: AccessibilityPreferences(reduceMotion: true)).motion

        for isQuick in [false, true] {
            let step = IslandTransition(from: .expanded(.hover), to: .hidden, isQuick: isQuick)
            guard case let .spring(fade) = motion.backdropFade(for: step),
                  case let .spring(close) = motion.motion(for: step)
            else {
                Issue.record("expected springs")
                return
            }
            #expect(fade.duration < close.duration)
            #expect(!fade.overshoots)
            #expect(reduced.backdropFade(for: step) == .fade(duration: 0.12))
        }
    }

    @Test("Content comes into focus from the top edge, and under Reduce Motion only fades")
    func contentEntrance() {
        let standard = IslandStyle.resolve(for: .standard).motion
        let reduced = IslandStyle.resolve(for: AccessibilityPreferences(reduceMotion: true)).motion
        let opening = IslandTransition(from: .hidden, to: .expanded(.hover))

        let open = ContentEntrance.expanded(from: 0.565)
        #expect(standard.motion(for: opening).entrance(open) == ContentEntrance(scale: 0.565, blur: 16))
        #expect(standard.motion(for: opening).entrance(.collapsed) == ContentEntrance(scale: 1, blur: 10))
        #expect(reduced.motion(for: opening).entrance(open) == ContentEntrance(scale: 1, blur: 0))
    }

    @Test("The pointer gets a short springy lift, which settles back almost without a bounce")
    func hoverLiftWithoutReduceMotion() {
        let motion = IslandStyle.resolve(for: .standard).motion

        #expect(motion.hoverLift(lifting: true) == .bounce(duration: 0.35, bounce: 0.45))
        #expect(motion.hoverLift(lifting: false) == .bounce(duration: 0.35, bounce: 0.05))
        #expect(HoverLift.standard.width > 0 && HoverLift.standard.height > 0)
    }

    @Test("Colour is never the only state cue, and the hit floor always holds",
          arguments: 0..<16)
    func invariantsHoldForEveryCombination(mask: Int) {
        let preferences = AccessibilityPreferences(
            reduceMotion: mask & 1 != 0,
            reduceTransparency: mask & 2 != 0,
            increaseContrast: mask & 4 != 0,
            differentiateWithoutColor: mask & 8 != 0
        )

        let style = IslandStyle.resolve(for: preferences)

        #expect(style.requiresNonColorStateCue)
        #expect(style.minimumHitTarget == IslandStyle.hitTargetFloor)
    }
}
