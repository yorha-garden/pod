import SwiftUI

/// Which of the two island panels a root view is drawing.
public enum IslandSurface: Sendable {
    /// The island itself, and everything that can be pressed.
    case content
    /// Only its shadow: the same layout, laid out identically and moving on
    /// the same springs, with nothing drawn but what goes behind the island.
    case backdrop
}

/// The island, across every state, inside the canvas it morphs in.
///
/// The canvas is the whole panel and almost all of it stays clear — the panel
/// lets the pointer through wherever nothing is drawn — with the island
/// pinned to its top centre, directly under the camera housing.
public struct IslandRootView: View {
    @ObservedObject private var controller: IslandController
    @ObservedObject private var media: NowPlayingStore
    @ObservedObject private var battery: BatteryMonitor
    @ObservedObject private var layout: IslandLayout
    @ObservedObject private var volume: VolumeMonitor
    /// Not observed here: only the controls that light up follow it.
    private let pointer: IslandPointer
    private let sound: SoundLevels?
    private let surface: IslandSurface
    private let blursBackdrop: Bool

    @FocusState private var focus: IslandFocus?

    public init(
        controller: IslandController,
        media: NowPlayingStore,
        battery: BatteryMonitor,
        layout: IslandLayout,
        volume: VolumeMonitor,
        pointer: IslandPointer,
        sound: SoundLevels? = nil,
        surface: IslandSurface = .content,
        blursBackdrop: Bool = false
    ) {
        self.controller = controller
        self.media = media
        self.battery = battery
        self.layout = layout
        self.volume = volume
        self.pointer = pointer
        self.sound = sound
        self.surface = surface
        self.blursBackdrop = blursBackdrop
    }

    public var body: some View {
        ZStack(alignment: .top) {
            if surface == .backdrop, blursBackdrop {
                backdropBlur
            }
            if showsIsland {
                island
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .environment(\.isInFocus, surface == .content)
        .environment(\.soundLevels, sound)
        // The island is black — the housing grown — so it is drawn in the
        // dark appearance whatever the system's, and `.primary` text on it is
        // light.
        .environment(\.colorScheme, .dark)
    }

    /// Hidden, the island stays only as a resting target, and only where a
    /// housing gives it somewhere invisible to sit.
    private var showsIsland: Bool {
        controller.state.isVisible || controller.hasRestingTarget
    }

    private var motion: IslandMotion {
        controller.style.motion.motion(for: controller.transition)
    }

    /// The island: one persistent outline whose size is given per state and
    /// springs between them, drawn from the top centre of a container that
    /// never changes. The content is swapped with a transition and clipped to
    /// the outline, and the surface is drawn behind it, reaching past it for
    /// the hover lift.
    private var island: some View {
        let size = islandSize
        let pull = pullEffect
        let lift = HoverLift.outset(
            lifted: isLifted && !controller.isPeeking,
            pressed: isDipped,
            showsMusic: controller.state == .collapsed(.nowPlaying)
        )
        let metrics = NotchShapeMetrics.metrics(
            for: controller.state,
            lifted: isLifted,
            isPeeking: controller.isPeeking
        )
        let shape = NotchShape(metrics, size: size)
        // The surface alone takes the lift and the pull, so they grow the
        // shape without moving the content or changing the size the island
        // reports — the pointer region stays still under a pointer that is
        // resting on the edge.
        let outline = NotchShape(
            metrics
                .growing(top: pull.topRadius, bottom: pull.bottomRadius),
            size: CGSize(
                width: size.width + lift.width + pull.width,
                height: size.height + lift.height + pull.height
            )
        )

        return ZStack {
            content
                .scaleEffect(pull.contentScale, anchor: .top)
                .blur(radius: pull.contentBlur)
                .opacity(pull.contentOpacity)
        }
        .overlay(alignment: .top) {
            if controller.state.isExpanded {
                PullShade(opacity: pull.shade)
            }
        }
        // The island's size, sprung with the outline, so the content is laid
        // out in the island as it is on this frame and not as it will be.
        .frame(width: size.width, height: size.height)
        .modifier(SurfaceAccessibility(surface: surface, value: stateDescription))
        .opacity(surface == .content ? 1 : 0)
        .allowsHitTesting(surface == .content)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // Clipped to the island before anything goes behind it, so the
        // content never spills past the outline — the lifted one, because the
        // cover moves out with the lift.
        .clipShape(outline)
        .contentShape(shape)
        .background {
            surfaceBackground(outline)
        }
        .scaleEffect(x: 1, y: pull.heightScale, anchor: .top)
        // Innermost wins: a step between states moves everything on its
        // spring, the lift and the dip included, so opening from a lifted or
        // pressed island starts where it is. A lift or dip on its own uses
        // its own spring.
        .animation(motion.shapeAnimation, value: controller.state)
        .animation(controller.style.motion.peekSpring?.animation, value: controller.isPeeking)
        .animation(controller.style.motion.peekSpring?.animation, value: showsVolumeRow)
        .animation(
            controller.style.motion.pullSpring(for: controller.pull, in: controller.state)?.animation,
            value: controller.pull
        )
        .animation(controller.style.motion.pressDip?.animation, value: isDipped)
        .animation(controller.style.motion.hoverLift(lifting: isLifted)?.animation, value: isLifted)
        .onChange(of: focus) { _, latest in
            // Tells the dismiss timer that someone is holding focus.
            if surface == .content {
                controller.setKeyboardFocus(latest != nil)
            }
        }
        .onChange(of: size, initial: true) { _, size in
            // Where the morph is heading: the app layer sizes the canvas and
            // tracks the pointer by it.
            if surface == .content {
                layout.islandSize = size
            }
        }
    }

    /// A soft blur of the desktop around the open island. It keeps the open
    /// size and only fades, so it never chases the island's edge. Wherever a
    /// hard edge or less translucency is asked for, it stays away.
    private var backdropBlur: some View {
        let open = layout.geometry.islandSize(for: .expanded(.hover), withVolume: showsVolumeRow)
        let size = layout.geometry.backdropBlurSize(behind: open)
        let isShown = controller.state.isExpanded && controller.style.background == .material

        return BackdropBlurView(
            radius: NotchGeometry.backdropBlurRadius,
            feather: NotchGeometry.backdropBlurFeather
        )
            .frame(width: size.width, height: size.height)
            .opacity(isShown ? 1 : 0)
            .animation(
                controller.style.motion.backdropFade(for: controller.transition).fadeAnimation,
                value: isShown
            )
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// The size the island springs toward in the current state.
    private var islandSize: CGSize {
        layout.geometry.islandSize(
            for: controller.state,
            showing: collapsedKind,
            withVolume: showsVolumeRow
        )
    }

    private var collapsedKind: NotchGeometry.CollapsedContent {
        switch notice {
        case .some: .notice
        case nil: controller.isPeeking ? .peek : .nowPlaying
        }
    }

    /// What the collapsed island says instead of showing the music.
    private var notice: IslandNotice? {
        if let level = controller.level, !controller.state.isExpanded {
            return .level(level)
        }
        if controller.state == .collapsed(.event(.batteryLow)) {
            return .battery(battery.status)
        }
        return nil
    }

    /// The slider's row, asked for or lent to a level that has just changed.
    private var showsVolumeRow: Bool {
        controller.state.isExpanded && (controller.showsVolume || controller.level != nil)
    }

    /// What the island holds: everything it can show, of which one is in focus.
    ///
    /// They are kept rather than inserted and removed, because a view on its way
    /// out is no longer laid out: the cover would stay put while the island
    /// shrank past it. Kept, each fills the island at every size on the way, so
    /// what lies against an edge travels with that edge, and nothing slides on
    /// its own. The ones out of focus take no pointer and no keyboard, do not
    /// redraw, and are not there for VoiceOver.
    private var content: some View {
        let shown = shownContent

        return ZStack {
            if shown == .resting {
                RestingTargetView(
                    onExpand: { controller.expandFromClick() },
                    onPressChange: reportPress
                )
            }

            CollapsedContentView(
                media: media.snapshot,
                artwork: media.artwork,
                isPeeking: controller.isPeeking,
                isLifted: isLifted,
                style: controller.style,
                earWidth: max((islandSize.width - layout.geometry.collapsedGap) / 2, 0),
                skip: controller.skip,
                pointer: pointer,
                onExpand: { controller.expandFromClick() },
                onPressChange: reportPress,
                onCommand: { media.send($0) }
            )
            .modifier(ContentFocus(isShown: shown == .music, entrance: .collapsed, motion: motion))

            NoticeView(
                notice: notice,
                media: media.snapshot,
                style: controller.style,
                onExpand: { controller.expandFromClick() },
                onPressChange: reportPress
            )
            .modifier(ContentFocus(isShown: shown == .notice, entrance: .notice, motion: motion))

            ExpandedContentView(
                media: media.snapshot,
                artwork: media.artwork,
                position: media.position,
                isShuffling: media.isShuffling,
                level: controller.level,
                volume: volume.volume,
                outputSymbol: volume.outputSymbol,
                showsVolume: showsVolumeRow,
                style: controller.style,
                skip: controller.skip,
                pointer: pointer,
                focus: $focus,
                onCommand: { media.send($0) },
                onVolume: { volume.set($0) },
                onToggleVolume: { controller.showsVolume.toggle() }
            )
            // At its own width whatever the island's is on the way: only the
            // scale brings it in.
            .frame(width: openSize.width)
            .modifier(ContentFocus(
                isShown: shown == .open,
                entrance: .expanded(from: openingScale),
                motion: motion
            ))
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
        }
    }

    private enum ShownContent {
        case resting, music, notice, open
    }

    private var shownContent: ShownContent {
        switch controller.state {
        case .hidden: .resting
        case .collapsed: notice == nil ? .music : .notice
        case .expanded: .open
        }
    }

    private var openSize: CGSize {
        layout.geometry.islandSize(for: .expanded(.hover), withVolume: showsVolumeRow)
    }

    /// The width the open content starts from and returns to, as a fraction of
    /// its own: that of the closed island. Next to music that is most of the way
    /// there already.
    private var openingScale: CGFloat {
        guard !controller.state.isExpanded else { return 1 }
        return min(max(islandSize.width, layout.geometry.collapsedGap) / openSize.width, 1)
    }

    private func reportPress(_ pressed: Bool) {
        if surface == .content {
            controller.setPressed(pressed)
        }
    }

    @ViewBuilder
    private func surfaceBackground(_ shape: NotchShape) -> some View {
        switch surface {
        case .content:
            IslandBackground(style: controller.style, shape: shape)
        case .backdrop:
            // Always there, so it moves with the island on the same spring:
            // inserted only when the island showed, it appeared at its final
            // size and faded in, a box at the open size behind an island
            // still growing — and lingered at that size while it shrank. Only
            // the shadow comes and goes. It falls only where there is an
            // island to lift, and only where translucent falloff is wanted; at
            // rest the island is invisible on purpose, so it casts nothing.
            shape
                .fill(.black)
                .shadow(color: .black.opacity(castsShadow ? 0.45 : 0), radius: 14, y: 6)
        }
    }

    // MARK: Swipe

    /// Nothing under Reduce Motion: the swipe works, the island holds still.
    private var pullEffect: PullEffect {
        guard controller.style.motion.allowsGeometryMorph else { return .none }
        return .resolve(controller.pull, in: controller.state)
    }

    // MARK: Hover lift

    /// The island grows a few points while the pointer rests on it, before it
    /// opens: the acknowledgement that the pointer has been noticed. Never
    /// while open, and never under Reduce Motion.
    private var isLifted: Bool {
        controller.hasPointerInside
            && !controller.state.isExpanded
            && controller.style.motion.allowsGeometryMorph
    }

    private var castsShadow: Bool {
        controller.state.isVisible && controller.style.background == .material
    }

    /// A held click on the lifted island dips it back, until the release
    /// opens it.
    private var isDipped: Bool {
        isLifted && controller.isPressed && controller.style.motion.pressDip != nil
    }

    private var stateDescription: String {
        switch controller.state {
        case .hidden: "Hidden"
        case .collapsed: "Collapsed"
        case .expanded: "Expanded"
        }
    }
}

/// The shade that falls from the housing over the open content as a swipe
/// pushes the island back up.
private struct PullShade: View {
    let opacity: Double

    var body: some View {
        RadialGradient(
            stops: [
                .init(color: .black.opacity(opacity), location: 0.625),
                .init(color: .black.opacity(0), location: 1),
            ],
            center: .top,
            startRadius: 0,
            endRadius: 90
        )
        .scaleEffect(x: 1.8, y: 1, anchor: .top)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The content surface is the accessible one: a container with a name and a
/// state, so VoiceOver announces "Pod, expanded" rather than an anonymous
/// group. The backdrop is decoration and is not there at all.
private struct SurfaceAccessibility: ViewModifier {
    let surface: IslandSurface
    let value: String

    func body(content: Content) -> some View {
        switch surface {
        case .content:
            content
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Pod")
                .accessibilityValue(value)
        case .backdrop:
            content
                .accessibilityHidden(true)
        }
    }
}
