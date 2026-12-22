import Foundation

/// How long the island stays up before dismissing itself.
///
/// A fixed, short auto-dismiss is the most common accessibility defect in this
/// class of UI. Four seconds is ample if you glanced at it; it is nothing if a
/// screen reader is still reading the second line, or if reaching the trackpad
/// takes you a moment. So the timeout is derived rather than constant, and it
/// is never allowed to pull focus away from someone who is holding it.
public struct DismissPolicy: Equatable, Sendable {
    public enum Outcome: Equatable, Sendable {
        case dismiss(after: TimeInterval)
        /// Stays until the user dismisses it — Escape, the hotkey, or a click.
        case stayUntilDismissed
    }

    /// What the user explicitly asked for, which outranks everything below.
    public enum UserPreference: Equatable, Sendable {
        case automatic
        case never
        case fixed(TimeInterval)
    }

    /// Timeout for a glance with no accessibility settings in play.
    public var base: TimeInterval
    /// Timeout for a level the user has just changed. Shorter, because they
    /// know what they did and only want to see where it landed.
    public var glance: TimeInterval
    /// How long a new track's name shows.
    public var peek: TimeInterval
    /// How long paused music keeps the island out.
    public var idle: TimeInterval
    /// Applied when the preferences imply assistive use.
    public var assistiveMultiplier: Double
    public var userPreference: UserPreference

    public init(
        base: TimeInterval = 4,
        glance: TimeInterval = 1.5,
        peek: TimeInterval = 2,
        idle: TimeInterval = 3,
        assistiveMultiplier: Double = 3,
        userPreference: UserPreference = .automatic
    ) {
        self.base = base
        self.glance = glance
        self.peek = peek
        self.idle = idle
        self.assistiveMultiplier = assistiveMultiplier
        self.userPreference = userPreference
    }

    public func outcome(
        reason: PresentationReason,
        hasKeyboardFocus: Bool,
        hasPointerInside: Bool = false,
        preferences: AccessibilityPreferences
    ) -> Outcome {
        // Keyboard focus and the pointer both mean someone is using the
        // island right now, and neither is ever taken away on a timer.
        let isHeld = hasKeyboardFocus || hasPointerInside

        // There for the music, and gone with it rather than on a timer.
        if reason == .nowPlaying {
            return .stayUntilDismissed
        }

        switch userPreference {
        case .never:
            return .stayUntilDismissed
        case let .fixed(interval):
            // Still never yanked out from under a held focus or the pointer.
            return isHeld ? .stayUntilDismissed : .dismiss(after: interval)
        case .automatic:
            break
        }

        // Dismissing a panel that holds the keyboard focus drops the user's
        // place in the focus order with no warning. The pointer gets the same
        // rule: what it rests on stays until it leaves — WCAG 1.4.13's
        // "hoverable" and "persistent".
        if isHeld {
            return .stayUntilDismissed
        }

        // They pressed the hotkey. Taking it away on a timer means racing a
        // user who deliberately asked for the thing.
        if reason == .keyboard {
            return .stayUntilDismissed
        }

        if case let .event(event) = reason, event.isLevel {
            return .dismiss(after: lengthened(glance, for: preferences))
        }

        return .dismiss(after: lengthened(base, for: preferences))
    }

    /// Any of the times above, given the preferences in play.
    public func lengthened(_ time: TimeInterval, for preferences: AccessibilityPreferences) -> TimeInterval {
        preferences.impliesAssistiveUse ? time * assistiveMultiplier : time
    }
}
