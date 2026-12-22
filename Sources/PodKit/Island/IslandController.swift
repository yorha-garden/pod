import Foundation

/// Owns when the island is on screen, how long it stays, and what is said.
///
/// Preferences arrive through `updatePreferences` rather than being observed
/// here, which keeps Combine and `NSWorkspace` out of the controller and lets
/// the dismiss scheduling be tested directly.
@MainActor
public final class IslandController: ObservableObject {
    @Published public private(set) var state: IslandState = .hidden

    /// The step the island last took, so the view can move it the way that
    /// step calls for: growing, shrinking, or holding its size.
    @Published public private(set) var transition: IslandTransition = .none
    @Published public private(set) var style: IslandStyle

    /// Whether the panel currently holds the keyboard focus. The dismiss
    /// timer consults this, so focus is never pulled away on a timer.
    @Published public private(set) var hasKeyboardFocus = false

    /// Whether the pointer is over the island. Like keyboard focus, it holds
    /// the island open: nothing the pointer rests on is taken away on a timer.
    @Published public private(set) var hasPointerInside = false

    /// Whether a click is being held down on the island. The release is what
    /// opens it; while held, the island dips.
    @Published public private(set) var isPressed = false

    /// How far a swipe in progress has pulled the island.
    @Published public private(set) var pull: IslandPull = .none

    /// How far a sideways swipe in progress has got toward changing the track.
    @Published public private(set) var skip: SkipPull = .none

    /// A level the user has just changed, for as long as it is shown.
    @Published public private(set) var level: LevelReading?

    /// Whether the collapsed island is hanging down to name a new track.
    @Published public private(set) var isPeeking = false

    /// Whether the open island shows its volume slider.
    @Published public var showsVolume = false

    /// Called when a sideways swipe changes the track.
    public var onSkip: ((MediaCommand) -> Void)?

    /// Whether the panel stays at the notch while hidden, as something for the
    /// pointer to rest on and click. Set by the app layer from the display:
    /// only where a camera housing gives it somewhere invisible to sit.
    @Published public var hasRestingTarget = false

    public var policy: DismissPolicy

    /// Whether resting the pointer on the island opens it. Off by default:
    /// the pointer lifts the island to show it has been noticed, and a click
    /// opens it, so nothing opens under a pointer parked at the top of the
    /// screen. Read from `ExpandIslandOnHover` by the app layer.
    public var expandsOnHover = false

    /// The defaults key that turns `expandsOnHover` on.
    public static let expandsOnHoverKey = "ExpandIslandOnHover"

    /// How long the pointer must rest on the island before it expands, when
    /// hover opens it at all, so crossing the notch on the way to the menu bar
    /// does not open it.
    public var hoverIntentDelay: TimeInterval = 0.25

    /// How long a level must hold still before it is spoken, so holding a key
    /// down says where it ended up and not every step on the way.
    public var levelSettleDelay: TimeInterval = 0.5

    private var preferences: AccessibilityPreferences
    private let sink: AnnouncementSink
    private var coalescer = AnnouncementCoalescer()
    private var swipe = IslandSwipe()
    /// Set while a new state is being published, when `state` still reads as
    /// the one being left.
    private var isMoving = false
    private var dismissWork: DispatchWorkItem?
    private var hoverWork: DispatchWorkItem?
    private var levelWork: DispatchWorkItem?
    private var levelSpeechWork: DispatchWorkItem?
    private var peekWork: DispatchWorkItem?
    private var idleWork: DispatchWorkItem?
    /// The second half of a hand-over, waiting for the first.
    private var handOverWork: DispatchWorkItem?
    /// Set while either half of a hand-over moves the island.
    private var isHandingOver = false
    /// What a level interrupted, to go back to after it.
    private var interrupted: IslandState?

    /// Whether there is music to stay out for.
    private var hasMusic = false
    /// Whether the user has sent the island away while music plays. A new
    /// track brings it back.
    private var isSentAway = false

    /// Where the island goes when it has nothing else to show.
    private var restingState: IslandState {
        hasMusic && !isSentAway ? .collapsed(.nowPlaying) : .hidden
    }

    /// How long the island takes to draw back into the housing before it comes
    /// out again showing something else.
    static let handOverDelay: TimeInterval = 0.3

    public init(
        preferences: AccessibilityPreferences = .standard,
        policy: DismissPolicy = DismissPolicy(),
        sink: AnnouncementSink
    ) {
        self.preferences = preferences
        self.policy = policy
        self.sink = sink
        self.style = IslandStyle.resolve(for: preferences)
    }

    /// Fed from `AccessibilityPreferencesObserver` by the app layer.
    ///
    /// Re-runs the dismiss schedule, so turning VoiceOver on while the island
    /// is up extends the timeout already in flight instead of only the next.
    public func updatePreferences(_ latest: AccessibilityPreferences) {
        guard latest != preferences else { return }

        preferences = latest
        style = IslandStyle.resolve(for: latest)
        rescheduleDismiss()
    }

    /// Show the island, or change what it is showing.
    ///
    /// Announcements are coalesced here, so callers can push state as often as
    /// they like without talking over the user.
    public func present(_ newState: IslandState, announcing announcement: Announcement? = nil) {
        let wasHidden = !state.isVisible
        move(to: newState)

        if wasHidden {
            // A fresh presentation: whatever was said last time is no longer
            // what the user is listening for, so let the next message through.
            coalescer.reset()
        }

        if let announcement {
            announce(announcement)
        }

        rescheduleDismiss()
    }

    /// Bring the island out for something the machine did. An open island
    /// already shows it, and is not closed under whoever is using it.
    public func notify(_ event: SystemEvent, announcing announcement: Announcement) {
        if state.isExpanded {
            announce(announcement)
        } else if state == .collapsed(.nowPlaying) {
            announce(announcement)
            handOver { $0.present(.collapsed(.event(event))) }
        } else {
            present(.collapsed(.event(event)), announcing: announcement)
        }
    }

    /// Whether the collapsed island shows something that shares nothing with
    /// the music, so that going from one to the other is not a change of size
    /// but a hand-over.
    private var showsOtherThanMusic: Bool {
        guard case let .collapsed(.event(event)) = state else { return false }
        return event != .mediaChanged
    }

    /// Told what the player is doing: playing, paused, or nothing at all.
    ///
    /// The island stays out for as long as music plays, and a few seconds into
    /// a pause, which is often a short one.
    public func setMusic(isPlaying: Bool?) {
        idleWork?.cancel()
        idleWork = nil

        switch isPlaying {
        case true:
            hasMusic = true
            if !state.isVisible, handOverWork == nil {
                settle()
            }
        case false where hasMusic:
            idleWork = after(policy.lengthened(policy.idle, for: preferences)) { $0.endMusic() }
        default:
            endMusic()
        }
    }

    private func endMusic() {
        hasMusic = false
        isSentAway = false
        if state == .collapsed(.nowPlaying) {
            // Under the pointer it stays, like anything else. Leaving it takes
            // the island away.
            guard !hasPointerInside else { return }
            move(to: .hidden)
        }
    }

    /// Name a new track: the island hangs down for a moment with its title.
    public func showTrack(announcing announcement: Announcement) {
        isSentAway = false
        announce(announcement)

        // Open, the title is already on show; a level is over in a moment.
        guard !state.isExpanded, !state.isForLevel, handOverWork == nil else { return }

        if state != restingState {
            settle()
        }
        guard state == .collapsed(.nowPlaying) else { return }

        isPeeking = true
        peekWork?.cancel()
        peekWork = after(policy.lengthened(policy.peek, for: preferences)) { $0.endPeek() }
    }

    private func endPeek() {
        peekWork = nil
        // Not taken away from under the pointer; it goes when that does.
        guard !hasPointerInside else { return }
        isPeeking = false
    }

    /// Go to rest, wherever that is just now.
    private func settle() {
        guard state != restingState else { return }
        move(to: restingState)
        rescheduleDismiss()
    }

    /// Show a level the user has just changed.
    ///
    /// The collapsed island draws back into the housing first and comes out
    /// again with the level, then the same way back to what it was showing. An
    /// open one shows it in a row of its own for the same short while.
    public func showLevel(_ reading: LevelReading) {
        if state.isExpanded {
            level = reading
            scheduleLevelEnd()
            rescheduleDismiss()
        } else if state.isForLevel || !state.isVisible {
            level = reading
            if handOverWork == nil || state.isForLevel {
                present(.collapsed(.event(reading.event)))
            }
        } else {
            if case .collapsed(.event) = state {
                interrupted = state
            }
            handOver { $0.present(.collapsed(.event(reading.event))) }
            level = reading
        }

        levelSpeechWork?.cancel()
        levelSpeechWork = after(levelSettleDelay) { controller in
            controller.announce(Announcement(reading.accessibilityDescription, priority: .medium))
        }
    }

    private func scheduleLevelEnd() {
        levelWork?.cancel()
        levelWork = after(policy.lengthened(policy.glance, for: preferences)) { controller in
            controller.level = nil
        }
    }

    /// Draw back into the housing, then do the next thing. Straight to it where
    /// there is no housing to draw into, or where nothing should travel.
    private func handOver(to next: @escaping @MainActor (IslandController) -> Void) {
        guard hasRestingTarget, style.motion.allowsGeometryMorph else {
            level = nil
            next(self)
            return
        }
        isHandingOver = true
        defer { isHandingOver = false }
        move(to: .hidden)
        handOverWork = after(Self.handOverDelay) { controller in
            controller.handOverWork = nil
            controller.isHandingOver = true
            defer { controller.isHandingOver = false }
            // A level changed in the meantime comes first.
            if let level = controller.level {
                controller.present(.collapsed(.event(level.event)))
            } else {
                next(controller)
            }
        }
    }

    private func after(
        _ delay: TimeInterval,
        _ action: @escaping @MainActor (IslandController) -> Void
    ) -> DispatchWorkItem {
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                action(self)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        return work
    }

    private func announce(_ announcement: Announcement) {
        if let admitted = coalescer.admit(announcement, at: Date()) {
            sink.post(admitted)
        }
    }

    /// - Parameter quickly: shrink faster, because the user has already moved
    ///   on to something else.
    public func dismiss(quickly: Bool = false) {
        cancelPendingDismiss()
        // An explicit dismiss outranks a hover that was about to expand.
        cancelHoverIntent()

        guard state.isVisible else { return }

        hasKeyboardFocus = false

        if state.isForLevel, let next = interrupted {
            interrupted = nil
            handOver { $0.present(next) }
            return
        }
        if showsOtherThanMusic, restingState.isVisible {
            handOver { $0.settle() }
            return
        }
        if state == .collapsed(.nowPlaying) {
            // Nothing sends this one away but the user.
            isSentAway = true
        }
        move(to: restingState, quickly: quickly)
        rescheduleDismiss()
    }

    /// The transition is published first, so a view rebuilt for the new state
    /// already knows which way it is going.
    private func move(to newState: IslandState, quickly: Bool = false) {
        isMoving = true
        defer { isMoving = false }

        // Whatever moved the island, a pull on where it was is over.
        swipe.cancel()
        pull = .none
        skip = .none

        handOverWork?.cancel()
        handOverWork = nil
        if newState != .collapsed(.nowPlaying) {
            peekWork?.cancel()
            peekWork = nil
            isPeeking = false
        }

        if !newState.isExpanded {
            showsVolume = false
        }

        let wasForLevel = state.isForLevel
        transition = IslandTransition(
            from: state,
            to: newState,
            isQuick: quickly,
            isHandOver: isHandingOver || wasForLevel || newState.isForLevel
        )
        state = newState

        // An island out only for a level takes it away with itself. One that
        // has become something else needs the level taken off it.
        if !newState.isVisible || newState.isForLevel {
            levelWork?.cancel()
            levelWork = nil
        } else if wasForLevel {
            scheduleLevelEnd()
        }
        if !newState.isVisible || newState == .collapsed(.nowPlaying) {
            level = nil
        }
    }

    /// Called by the view layer as focus enters and leaves the panel.
    public func setKeyboardFocus(_ focused: Bool) {
        guard focused != hasKeyboardFocus else { return }

        hasKeyboardFocus = focused
        // Focus arriving cancels any pending dismiss; focus leaving restarts
        // the clock from now rather than resuming a stale deadline.
        rescheduleDismiss()
    }

    /// Called by the app layer as the pointer enters and leaves the island.
    ///
    /// Entering starts the hover intent where hover opens the island. Leaving
    /// cancels it, and closes an island the pointer opened; anything else gets
    /// its dismiss clock restarted. Hovering never takes the keyboard focus —
    /// only a click or the hotkey does — so typing elsewhere keeps working.
    public func setPointerInside(_ inside: Bool) {
        guard inside != hasPointerInside else { return }

        hasPointerInside = inside
        cancelHoverIntent()

        if !inside, closesWhenPointerLeaves {
            dismiss()
            return
        }

        if !inside, !isMoving, state == .collapsed(.nowPlaying) {
            // What only the pointer was keeping.
            if isPeeking, peekWork == nil {
                isPeeking = false
            }
            if !hasMusic {
                settle()
            }
        }

        if inside, expandsOnHover, !state.isExpanded {
            hoverWork = after(hoverIntentDelay) { $0.expandFromHover() }
        }

        rescheduleDismiss()
    }

    /// Whether the pointer leaving is enough to close the island.
    ///
    /// Only for an island the pointer opened: one summoned from the keyboard,
    /// or holding the keyboard focus, is not the pointer's to take away.
    /// Someone using assistive technology, or who chose their own timeout,
    /// keeps the clock instead, because a pointer that slips off is not a
    /// decision to close.
    private var closesWhenPointerLeaves: Bool {
        !isMoving
            && state == .expanded(.hover)
            && !hasKeyboardFocus
            && !preferences.impliesAssistiveUse
            && policy.userPreference == .automatic
    }

    /// Called by the view layer as a click is pressed and released on the
    /// island. Pressing changes nothing but the dip, and holds off the hover
    /// intent that was about to open the island: the release decides.
    public func setPressed(_ pressed: Bool) {
        guard pressed != isPressed else { return }
        isPressed = pressed

        if pressed {
            cancelHoverIntent()
        }
    }

    /// Called by the app layer with a two-finger swipe over the island.
    ///
    /// - Parameters:
    ///   - delta: the fingers' movement, positive right and down.
    ///   - canSkip: whether there is a track for a sideways swipe to change.
    /// - Returns: whether the swipe has just gone far enough, which is worth a
    ///   tap under the fingers.
    @discardableResult
    public func swipe(by delta: CGSize, phase: IslandSwipe.Phase, canSkip: Bool = false) -> Bool {
        switch swipe.handle(delta: delta, phase: phase, state: state, canSkip: canSkip) {
        case .ignored:
            return false
        case let .pulled(latest):
            // The fingers have decided; a hover about to open it no longer does.
            cancelHoverIntent()
            pull = latest
            skip = .none
            return false
        case let .skipping(latest):
            cancelHoverIntent()
            let wasArmed = skip.isPulling && skip.isArmed
            pull = .none
            skip = latest
            return latest.isArmed && !wasArmed
        case .released:
            pull = .none
            skip = skip.letGo
            return false
        case let .skip(command):
            skip = skip.letGo
            onSkip?(command)
            announce(Announcement(command == .next ? "Next track" : "Previous track", priority: .medium))
            return false
        case .open:
            expandFromClick()
            return true
        case .close:
            dismiss()
            return true
        }
    }

    /// A click on the island, or on its resting target: expand at once.
    ///
    /// Announced, like the hotkey, because a deliberate press should be
    /// confirmed to someone who cannot see the result.
    public func expandFromClick() {
        cancelHoverIntent()

        guard !state.isExpanded else { return }

        present(.expanded(.hover), announcing: Announcement("Pod expanded", priority: .medium))
    }

    private func expandFromHover() {
        hoverWork = nil

        guard expandsOnHover, hasPointerInside, !state.isExpanded else { return }

        present(.expanded(.hover))
    }

    private func cancelHoverIntent() {
        hoverWork?.cancel()
        hoverWork = nil
    }

    private func rescheduleDismiss() {
        cancelPendingDismiss()

        guard let reason = state.reason else { return }

        let outcome = policy.outcome(
            reason: reason,
            hasKeyboardFocus: hasKeyboardFocus,
            hasPointerInside: hasPointerInside,
            preferences: preferences
        )

        guard case let .dismiss(after) = outcome else { return }

        dismissWork = self.after(after) { $0.dismiss() }
    }

    private func cancelPendingDismiss() {
        dismissWork?.cancel()
        dismissWork = nil
    }
}
