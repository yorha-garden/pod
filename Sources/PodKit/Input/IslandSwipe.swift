import CoreGraphics
import Foundation

/// How far a two-finger swipe has pulled the island, before it is let go.
public struct IslandPull: Equatable, Sendable {
    /// Points pulled, positive downward, already slowed by the resistance.
    public var travel: CGFloat
    /// The travel at which the pull is complete.
    public var reach: CGFloat

    public init(travel: CGFloat, reach: CGFloat) {
        self.travel = travel
        self.reach = reach
    }

    public static let none = IslandPull(travel: 0, reach: 1)

    public var isDown: Bool { travel > 0 }

    /// 0 at rest, 1 fully pulled.
    public var progress: CGFloat {
        min(abs(travel) / reach, 1)
    }
}

/// Turns a trackpad's scroll events into pulls on the island.
///
/// Down opens a closed island and up closes an open one, or sends a collapsed
/// one away. The island follows the fingers with growing resistance, and the
/// swipe takes effect once it is most of the way: at 90 percent of its reach.
/// Let go before that and the island springs back. One gesture does one thing:
/// after it has taken effect, the rest of it — and its momentum — is ignored.
public struct IslandSwipe: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        case began
        case changed
        case ended
    }

    public enum Outcome: Equatable, Sendable {
        /// Nothing for the island to do.
        case ignored
        /// The island follows the fingers.
        case pulled(IslandPull)
        /// Let go too early: the island springs back.
        case released
        case open
        case close
    }

    /// The share of the reach at which a swipe takes effect.
    public static let commitProgress: CGFloat = 0.9
    /// How much of the fingers' movement the island takes up before any
    /// resistance.
    static let follow: CGFloat = 0.75

    /// Every point moved since the gesture began, so its direction is judged
    /// on the whole of it.
    private var total: CGSize = .zero
    private var pull: IslandPull = .none
    private var isTracking = false

    public init() {}

    /// Drops the gesture in progress. The next one starts fresh.
    public mutating func cancel() {
        self = IslandSwipe()
    }

    /// Feeds one scroll event.
    ///
    /// - Parameter delta: the fingers' movement, positive right and down,
    ///   whatever the system's scroll direction is set to.
    public mutating func handle(delta: CGSize, phase: Phase, state: IslandState) -> Outcome {
        switch phase {
        case .began:
            cancel()
            isTracking = true
        case .ended:
            defer { cancel() }
            return pull == .none ? .ignored : .released
        case .changed:
            break
        }

        guard isTracking else { return .ignored }

        total.width += delta.width
        total.height += delta.height

        let isDown = total.height > 0
        guard
            abs(total.height) > abs(total.width),
            let reach = Self.reach(isDown: isDown, in: state)
        else {
            return .ignored
        }

        // Pulling further meets more resistance the further it already is;
        // easing back does not.
        let current = pull.isDown == isDown ? pull.travel : 0
        let isPullingFurther = (delta.height > 0) == isDown
        let resistance = isPullingFurther ? 1 - min(abs(current) / reach, 1) : 1
        let moved = current + delta.height * resistance * Self.follow
        let travel = isDown ? min(max(moved, 0), reach) : max(min(moved, 0), -reach)

        pull = IslandPull(travel: travel, reach: reach)

        if pull.progress >= Self.commitProgress, let outcome = Self.outcome(isDown: isDown, in: state) {
            cancel()
            return outcome
        }
        return .pulled(pull)
    }

    /// How far the island can be pulled in a direction, or nil where there is
    /// nothing to pull. Closing takes a longer swipe than opening, so that an
    /// open island is not lost to a stray scroll.
    private static func reach(isDown: Bool, in state: IslandState) -> CGFloat? {
        switch state {
        case .hidden: isDown ? 12 : nil
        case .collapsed: 12
        case .expanded: isDown ? 30 : 40
        }
    }

    /// What a finished swipe does. An open island pulled down only stretches.
    private static func outcome(isDown: Bool, in state: IslandState) -> Outcome? {
        if isDown {
            return state.isExpanded ? nil : .open
        }
        return .close
    }
}

/// How a pull shows on the island.
public struct PullEffect: Equatable, Sendable {
    /// Points the surface grows by, or shrinks by where negative.
    public var width: CGFloat = 0
    public var height: CGFloat = 0
    /// Points added to the top and bottom corner radii.
    public var topRadius: CGFloat = 0
    public var bottomRadius: CGFloat = 0
    /// The whole island's height, scaled from the top edge.
    public var heightScale: CGFloat = 1
    public var contentOpacity: Double = 1
    public var contentScale: CGFloat = 1
    public var contentBlur: CGFloat = 0
    /// How dark the shade falling from the housing over the content is.
    public var shade: Double = 0

    public static let none = PullEffect()

    public static func resolve(_ pull: IslandPull, in state: IslandState) -> PullEffect {
        guard pull != .none else { return .none }

        let progress = pull.progress
        var effect = PullEffect()

        switch (state.isExpanded, pull.isDown) {
        case (true, true):
            effect.heightScale = 1 + 0.04 * progress
        case (true, false):
            // On its way back into the housing.
            effect.heightScale = 1 - 0.15 * progress
            effect.contentOpacity = 1 - 0.15 * progress
            effect.contentBlur = 3 * progress
            effect.shade = progress
        case (false, true):
            // Being drawn out of it.
            effect.width = pull.travel
            effect.height = 0.75 * pull.travel
            effect.topRadius = 2 * progress
            effect.bottomRadius = 3 * progress
        case (false, false):
            effect.width = pull.travel
            effect.contentOpacity = 1 - 0.5 * progress
            effect.contentScale = 1 - 0.15 * progress
            effect.contentBlur = 1.5 * progress
        }
        return effect
    }
}
