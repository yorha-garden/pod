import SwiftUI

extension SpringCurve {
    /// The SwiftUI animation for this spring.
    public var animation: Animation {
        switch self {
        case let .bounce(duration, bounce):
            return .spring(Spring(duration: duration, bounce: bounce))
        case let .response(response, dampingFraction):
            return .spring(response: response, dampingFraction: dampingFraction)
        }
    }
}

extension IslandMotion {
    /// The animation the island's shape moves on, or none: under a fade the
    /// shape takes its new size at once and only the content changes, so
    /// nothing travels or scales.
    public var shapeAnimation: Animation? {
        switch self {
        case let .spring(curve):
            return curve.animation
        case .fade:
            return nil
        }
    }

    /// An animation for something that only changes its opacity, which is
    /// welcome under either motion.
    var fadeAnimation: Animation {
        switch self {
        case let .spring(curve):
            return curve.animation
        case let .fade(duration):
            return .easeInOut(duration: duration)
        }
    }

    /// The animation content comes into focus and goes out of it on.
    ///
    /// Mostly the island's own spring. Around a notice it keeps out of the
    /// island's way instead: gone before the island has shrunk, and back only
    /// once it has mostly grown, so that between two things the island is empty.
    func focusAnimation(isShown: Bool) -> Animation {
        guard self == .spring(MorphTiming.standard.notice) else { return fadeAnimation }
        return isShown ? .easeOut(duration: 0.28).delay(0.08) : .easeOut(duration: 0.12)
    }
}

/// Brings one of the things the island can show into focus, or takes it out:
/// scale from the top edge, where the island hangs, blur and opacity together.
struct ContentFocus: ViewModifier {
    let isShown: Bool
    /// How it looks out of focus, under the morph.
    let entrance: ContentEntrance
    let motion: IslandMotion

    func body(content: Content) -> some View {
        let away = motion.entrance(entrance)

        content
            .environment(\.isInFocus, isShown)
            .animation(motion.focusAnimation(isShown: isShown)) { content in
                content
                    .blur(radius: isShown ? 0 : away.blur)
                    .opacity(isShown ? 1 : 0)
            }
            .scaleEffect(isShown ? 1 : away.scale, anchor: .top)
            .disabled(!isShown)
            .allowsHitTesting(isShown)
            .accessibilityHidden(!isShown)
    }
}

extension EnvironmentValues {
    /// Off for what is laid out but not seen: the parts of the island out of
    /// focus, and all of the backdrop's copy. Nothing there keeps itself moving.
    var isInFocus: Bool {
        get { self[IsInFocusKey.self] }
        set { self[IsInFocusKey.self] = self[IsInFocusKey.self] && newValue }
    }
}

/// Spelled out, because the `@Entry` macro only ships with full Xcode.
private struct IsInFocusKey: EnvironmentKey {
    static let defaultValue = true
}
