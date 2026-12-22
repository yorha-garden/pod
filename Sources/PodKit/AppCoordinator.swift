import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI

/// Wires the system observers to the controller, and the controller to the
/// island's two panels.
@MainActor
public final class AppCoordinator: NSObject, NSApplicationDelegate {
    private let preferencesObserver = AccessibilityPreferencesObserver()
    private let battery = BatteryMonitor()
    private lazy var media: NowPlayingStore = NowPlayingStore { [weak self] command in
        self?.players.send(command)
    }
    private lazy var players: MusicPlayerMonitor = MusicPlayerMonitor(
        onChange: { [weak self] track in
            self?.mediaDidChange(to: track)
        },
        onArtwork: { [weak self] artwork in
            self?.media.updateArtwork(artwork)
        },
        onDetails: { [weak self] details in
            self?.media.update(position: details.position, isShuffling: details.isShuffling)
        }
    )
    private lazy var volume = VolumeMonitor { [weak self] reading in
        guard UserDefaults.standard.bool(forKey: Self.showsVolumeKey) else { return }
        self?.controller.showLevel(reading)
    }
    private lazy var brightness = BrightnessMonitor { [weak self] reading in
        self?.controller.showLevel(reading)
    }
    private lazy var levelKeys = LevelKeyTap { [weak self] key in
        self?.handle(key) ?? false
    }
    private let windowing = IslandWindowing(defaults: .standard)

    /// The defaults key that turns the tap under a resting pointer off.
    private static let hapticFeedbackKey = "HapticFeedback"

    /// The defaults key that turns the blur behind the open island off.
    private static let backdropBlurKey = "BackdropBlur"

    /// The defaults key that turns swiping the island open and closed off.
    private static let swipeGesturesKey = "SwipeGestures"

    /// The defaults key that turns showing volume changes off.
    private static let showsVolumeKey = "ShowVolumeChanges"

    /// The defaults key that turns showing brightness changes off, and with it
    /// Pod's use of the private DisplayServices framework.
    private static let showsBrightnessKey = "ShowBrightnessChanges"

    /// The defaults key that leaves the volume and brightness keys, and the
    /// display of what they change, to macOS.
    private static let takesLevelKeysKey = "TakeLevelKeys"

    /// The defaults key that keeps Pod from listening to the player. The bars
    /// then move on their own.
    private static let liveBarsKey = "LiveBars"

    /// Set once macOS has asked for the permission the keys need, so that a
    /// refusal is not met with the same question at every launch.
    private static let hasAskedForLevelKeysKey = "HasAskedForLevelKeys"

    private lazy var presenceObserver = SystemPresenceObserver(
        readsSpaceKind: windowing.usesPrivateWindowServerAPI
    )

    private lazy var controller = IslandController(
        preferences: preferencesObserver.preferences,
        sink: VoiceOverSink()
    )

    private lazy var layout = IslandLayout(geometry: Self.currentGeometry())

    private let pointer = IslandPointer()
    private let sound = SoundLevels()
    private lazy var soundTap = SoundTap(levels: sound)

    private var panel: IslandPanel?
    private var backdrop: IslandBackdropPanel?
    private var space: IslandSpace?
    private var hotKey: GlobalHotKey?
    private var pointerTracker: PointerTracker?
    private var cancellables: Set<AnyCancellable> = []
    private var lowBatteryWarning = LowBatteryWarning()

    public func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: [
            Self.hapticFeedbackKey: true,
            Self.backdropBlurKey: true,
            Self.swipeGesturesKey: true,
            Self.showsVolumeKey: true,
            Self.showsBrightnessKey: true,
            Self.takesLevelKeysKey: true,
            Self.liveBarsKey: true,
        ])
        controller.expandsOnHover = UserDefaults.standard.bool(forKey: IslandController.expandsOnHoverKey)
        controller.onSkip = { [weak self] command in
            self?.media.send(command)
        }
        buildPanels()
        updateRestingTarget()
        observe()
        installHotKey()

        // Show the resting island straight away. An overlay nobody knows is
        // there is its own accessibility problem.
        controller.present(.collapsed(.event(.mediaChanged)))
        players.start()
        // Always followed, for the open island's volume row.
        volume.start()
        followBrightness()
        startLevelKeys()
    }

    private func startLevelKeys() {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: Self.takesLevelKeysKey) else { return }

        levelKeys.start(asks: !defaults.bool(forKey: Self.hasAskedForLevelKeysKey))
        defaults.set(true, forKey: Self.hasAskedForLevelKeysKey)
    }

    /// Changes a level and shows it, or leaves the key to macOS: where Pod
    /// would not show the result, and where there is nothing it can change.
    private func handle(_ key: LevelKey) -> Bool {
        let presence = presenceObserver.presence
        guard !presence.isScreenLocked, presence.isSessionActive else { return false }

        let isVolume = switch key.action {
        case .volumeUp, .volumeDown, .mute: true
        case .brightnessUp, .brightnessDown: false
        }
        guard UserDefaults.standard.bool(forKey: isVolume ? Self.showsVolumeKey : Self.showsBrightnessKey) else {
            return false
        }
        guard let reading = isVolume ? volume.apply(key) : brightness.apply(key) else { return false }
        controller.showLevel(reading)
        return true
    }

    private func followBrightness() {
        guard UserDefaults.standard.bool(forKey: Self.showsBrightnessKey) else { return }
        brightness.followBuiltInDisplay()
    }

    public func applicationWillTerminate(_ notification: Notification) {
        soundTap.follow(nil)
        space?.tearDown()
    }

    // MARK: Building

    private func buildPanels() {
        let canvas = layout.geometry.canvasFrame(fitting: .zero)

        let panel = IslandPanel(contentRect: canvas)
        panel.contentView = IslandHostingView(rootView: IslandRootView(
            controller: controller,
            media: media,
            battery: battery,
            layout: layout,
            volume: volume,
            pointer: pointer,
            sound: sound,
            surface: .content
        ))
        panel.onCancel = { [weak self] in
            self?.controller.dismiss()
        }

        let backdrop = IslandBackdropPanel(contentRect: canvas)
        backdrop.contentView = IslandHostingView(rootView: IslandRootView(
            controller: controller,
            media: media,
            battery: battery,
            layout: layout,
            volume: volume,
            pointer: pointer,
            surface: .backdrop,
            blursBackdrop: windowing.usesPrivateWindowServerAPI
                && UserDefaults.standard.bool(forKey: Self.backdropBlurKey)
        ))

        self.panel = panel
        self.backdrop = backdrop

        if windowing.usesPrivateWindowServerAPI {
            space = IslandSpace()
        }

        pointerTracker = PointerTracker(
            onChange: { [weak self] inside in
                self?.controller.setPointerInside(inside)
                if inside {
                    self?.tap()
                }
            },
            onMove: { [weak self] location in
                self?.trackPointer(at: location)
            },
            onClickOutside: { [weak self] in
                self?.dismissOnClickElsewhere()
            },
            onSwipe: { [weak self] delta, phase in
                self?.swipe(by: delta, phase: phase)
            }
        )
    }

    /// A resting target only exists where a camera housing gives it somewhere
    /// invisible to sit. Anywhere else it would cover part of the menu bar, so
    /// the island is simply hidden there and the hotkey is the way in.
    private func updateRestingTarget() {
        controller.hasRestingTarget = layout.geometry.hasHousing
    }

    private func observe() {
        preferencesObserver.$preferences
            .sink { [weak self] latest in
                self?.controller.updatePreferences(latest)
                self?.followSound()
            }
            .store(in: &cancellables)

        controller.$state
            .sink { [weak self] state in
                self?.apply(state)
            }
            .store(in: &cancellables)

        layout.$islandSize
            .removeDuplicates()
            .sink { [weak self] size in
                self?.islandDidLayOut(at: size)
            }
            .store(in: &cancellables)

        // Locking, user switching, display sleep and Space changes can each
        // take the panels off screen or reorder them; every one is a cue to
        // put them back where they belong.
        presenceObserver.$presence
            .dropFirst()
            .sink { [weak self] presence in
                guard let self else { return }
                self.updateWindows(for: self.controller.state, presence: presence)
                self.followSound(presence: presence)
            }
            .store(in: &cancellables)

        battery.$status
            .removeDuplicates()
            .sink { [weak self] status in
                self?.warnIfNewlyLow(status)
            }
            .store(in: &cancellables)

        // Displays come and go — a lid closing onto an external monitor
        // takes the housing with it.
        NotificationCenter.default
            .publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in
                self?.displaysDidChange()
            }
            .store(in: &cancellables)
    }

    // MARK: Placing the windows

    /// `@Published` fires in `willSet`, so `state` here is the one arriving
    /// and `controller.state` still the one leaving. Nothing here measures
    /// SwiftUI: the panels are a fixed canvas, and the island morphs inside
    /// them once SwiftUI catches up.
    private func apply(_ state: IslandState) {
        updateWindows(for: state, presence: presenceObserver.presence)

        if state.isExpanded {
            players.refreshDetails()
        }
        if case .expanded(.keyboard) = state {
            // Summoned from the keyboard, so hand over the focus it asked
            // for — on the next turn, once SwiftUI has built the controls
            // there are to focus.
            DispatchQueue.main.async { [weak self] in
                guard let self, let panel = self.panel, self.controller.state == state else { return }
                panel.makeKey()
            }
        }
    }

    private func updateWindows(for state: IslandState, presence: SystemPresence) {
        guard let panel else { return }

        panel.allowsKeyFocus = windowing.allowsKeyFocus(presence: presence)

        guard windowing.panelsBelongOnScreen(
            state: state,
            hasRestingTarget: controller.hasRestingTarget,
            presence: presence
        ) else {
            hidePanels()
            // Nothing is under the pointer once the island is gone.
            pointerTracker?.region = .none
            controller.setPointerInside(false)
            return
        }

        // Hand the keyboard back before going to rest. A key panel at rest
        // would go on receiving the user's typing while showing nothing.
        if !state.isVisible, panel.isKeyWindow {
            hidePanels()
        }

        showPanels()
    }

    /// Orders the panels in if they are out, the backdrop first so it lands
    /// beneath, and (re)joins them to the private Space — ordering a window in
    /// puts it on the Space in front, so the move has to follow every order.
    private func showPanels() {
        guard let panel, let backdrop else { return }

        if !backdrop.isVisible {
            backdrop.orderFrontRegardless()
        }
        if !panel.isVisible {
            panel.orderFrontRegardless()
        }
        space?.add([backdrop, panel])
    }

    private func hidePanels() {
        guard let panel, let backdrop else { return }

        space?.remove([backdrop, panel])
        panel.orderOut(nil)
        backdrop.orderOut(nil)
    }

    /// The island has a new laid-out size: track the pointer over it, and
    /// grow the canvas if the island has outgrown it. Growing is never
    /// visible — the canvas is clear and keeps the island pinned to the same
    /// spot — so it is done at once, without animation.
    private func islandDidLayOut(at size: CGSize) {
        let geometry = layout.geometry
        pointerTracker?.region = HoverRegion(island: geometry.islandFrame(forSize: size))

        guard let panel, !geometry.canvas(panel.frame, fits: size) else { return }
        setCanvas(geometry.canvasFrame(fitting: size))
    }

    private func setCanvas(_ frame: CGRect) {
        panel?.setFrame(frame, display: false)
        backdrop?.setFrame(frame, display: false)
    }

    private func displaysDidChange() {
        layout.geometry = Self.currentGeometry()
        followBrightness()
        updateRestingTarget()
        setCanvas(layout.geometry.canvasFrame(fitting: layout.islandSize))
        pointerTracker?.region = HoverRegion(island: layout.islandFrame)
        updateWindows(for: controller.state, presence: presenceObserver.presence)
    }

    /// The display with a camera housing if there is one, since that is where
    /// the island belongs; otherwise the main display.
    private static func currentGeometry() -> NotchGeometry {
        let screen = NSScreen.screens.first(where: { NotchGeometry(screen: $0).hasHousing })
            ?? NSScreen.main
            ?? NSScreen.screens.first

        guard let screen else {
            return NotchGeometry(screenFrame: .zero)
        }
        return NotchGeometry(screen: screen)
    }

    // MARK: Input

    /// A click anywhere but the island closes it, like any other transient
    /// surface. Only an open island: a collapsed one is already out of the
    /// way and leaves on its own timer.
    private func dismissOnClickElsewhere() {
        guard controller.state.isExpanded else { return }
        controller.dismiss(quickly: true)
    }

    private func swipe(by delta: CGSize, phase: IslandSwipe.Phase) {
        guard UserDefaults.standard.bool(forKey: Self.swipeGesturesKey) else { return }
        if controller.swipe(by: delta, phase: phase, canSkip: media.snapshot != nil) {
            tap()
        }
    }

    /// The pointer's place in the canvas, for the controls to light up under.
    private func trackPointer(at location: CGPoint?) {
        guard let location, let frame = panel?.frame else {
            pointer.location = nil
            return
        }
        pointer.location = CGPoint(x: location.x - frame.minX, y: frame.maxY - location.y)
    }

    /// A light tap on the trackpad, as the pointer reaches the island and as a
    /// swipe takes effect. Hardware without haptics ignores it.
    private func tap() {
        guard UserDefaults.standard.bool(forKey: Self.hapticFeedbackKey) else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
    }

    /// Brings the island out for a new track, and only for that: pausing and
    /// resuming change what it shows, not whether it shows.
    private func mediaDidChange(to track: NowPlaying?) {
        let previous = media.snapshot
        media.update(track)
        controller.setMusic(isPlaying: track?.isPlaying)
        followSound()

        guard let track, track.isNews(after: previous) else { return }
        controller.showTrack(announcing: Announcement(track.accessibilityDescription, priority: .medium))
    }

    /// Listens to the player for as long as there are moving bars to look at:
    /// not while it is paused, with the screen locked or asleep, or under Reduce
    /// Motion, when they hold still.
    private func followSound(presence: SystemPresence? = nil) {
        let presence = presence ?? presenceObserver.presence
        let isSeen = !presence.isScreenLocked && !presence.areScreensAsleep && presence.isSessionActive
        let isWanted = UserDefaults.standard.bool(forKey: Self.liveBarsKey)
            && controller.style.motion.allowsGeometryMorph

        soundTap.follow(isSeen && isWanted ? players.playing : nil)
    }

    /// Brings the island out, and says so, only for the reading that makes
    /// the battery low or takes it a step lower — not for every percent it
    /// loses while low.
    private func warnIfNewlyLow(_ status: BatteryStatus) {
        guard lowBatteryWarning.shouldWarn(for: status) else { return }

        controller.notify(.batteryLow, announcing: Announcement(status.accessibilityDescription, priority: .high))
    }

    private func installHotKey() {
        // Control-Option-Space: unclaimed by the system, and reachable with
        // one hand or with Sticky Keys.
        hotKey = GlobalHotKey(
            keyCode: UInt32(kVK_Space),
            modifiers: UInt32(controlKey | optionKey)
        ) { [weak self] in
            MainActor.assumeIsolated {
                self?.toggleFromKeyboard()
            }
        }
    }

    private func toggleFromKeyboard() {
        if controller.state.isExpanded {
            controller.dismiss()
        } else {
            controller.present(
                .expanded(.keyboard),
                announcing: Announcement("Pod expanded", priority: .medium)
            )
        }
    }
}
