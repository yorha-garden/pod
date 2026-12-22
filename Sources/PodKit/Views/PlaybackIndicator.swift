import AppKit
import SwiftUI

extension EnvironmentValues {
    /// The sound the playing bars go by.
    var soundLevels: SoundLevels? {
        get { self[SoundLevelsKey.self] }
        set { self[SoundLevelsKey.self] = newValue }
    }
}

private struct SoundLevelsKey: EnvironmentKey {
    static let defaultValue: SoundLevels? = nil
}

/// Whether the music is on: bars that move while it plays and settle into a
/// row of dots while it does not, each in the colour of the part of the cover it
/// would lie over.
///
/// The bars follow the sound, the bass on the left. Where Pod may not listen to
/// it they move on their own.
/// Under Reduce Motion they hold still at different heights.
struct PlaybackIndicator: View {
    let isPlaying: Bool
    let bars: Int
    let spacing: CGFloat
    let height: CGFloat
    let artwork: Artwork?
    let style: IslandStyle

    @Environment(\.isInFocus) private var isInFocus
    @Environment(\.soundLevels) private var sound

    var body: some View {
        BarsView(
            state: BarsState(
                motion: motion,
                colors: (0..<bars).map(color)
            ),
            spacing: spacing,
            sound: sound
        )
        .frame(width: CGFloat(bars) * (BarsNSView.barWidth + spacing) - spacing, height: height)
        .accessibilityHidden(true)
    }

    private var motion: BarsState.Motion {
        if !isPlaying { return .resting }
        if !style.motion.allowsGeometryMorph { return .still }
        return isInFocus ? .moving : .held
    }

    private func color(of index: Int) -> Artwork.Tint {
        let grey = Artwork.Tint(red: 0.44, green: 0.44, blue: 0.44)
        guard let colors = artwork?.columns, !colors.isEmpty else { return grey }
        return colors[index * (colors.count - 1) / max(bars - 1, 1)]
    }

    /// Movement for when there is no sound to go by.
    ///
    /// Two waves of unrelated speed for each bar, so the pattern never seems
    /// to repeat. Between 0.25 and 1.
    static func level(of bar: Int, at time: TimeInterval) -> Double {
        let phase = Double(bar) * 1.7
        let wave = sin(time * 6.1 + phase) * 0.6 + sin(time * 9.7 + phase * 2.3) * 0.4
        return 0.625 + 0.375 * wave
    }
}

private struct BarsState: Equatable {
    enum Motion: Equatable {
        /// Dots: nothing is playing.
        case resting
        /// Under Reduce Motion: up, at different heights, and staying there.
        case still
        case moving
        /// Out of focus while the island shows something else. They stop where
        /// they are, and go on from there.
        case held
    }

    var motion: Motion
    var colors: [Artwork.Tint]
}

/// The bars themselves, as layers.
///
/// They move up to 48 times a second for as long as music plays. In SwiftUI every
/// one of those lays out and draws the whole island again; here it moves five
/// layers and nothing else.
private struct BarsView: NSViewRepresentable {
    let state: BarsState
    let spacing: CGFloat
    let sound: SoundLevels?

    func makeNSView(context: Context) -> BarsNSView {
        BarsNSView()
    }

    func updateNSView(_ view: BarsNSView, context: Context) {
        view.spacing = spacing
        view.sound = sound
        view.state = state
    }

    static func dismantleNSView(_ view: BarsNSView, coordinator: ()) {
        view.stop()
    }
}

private final class BarsNSView: NSView {
    static let barWidth: CGFloat = 2

    var spacing: CGFloat = 0
    var sound: SoundLevels?
    var state = BarsState(motion: .resting, colors: []) {
        didSet {
            guard state != oldValue else { return }
            rebuild()
            updateClock()
            // Settling into dots, and rising out of them, is a movement of its
            // own; while the bars move, each step is.
            place(animated: state.motion != oldValue.motion && (state.motion == .resting || state.motion == .still))
        }
    }

    private var bars: [CALayer] = []
    /// Where each bar stands on its way to the last height heard, 0 to 1.
    private var standing: [Double] = []
    private var lastTick: TimeInterval = 0
    private var clock: CADisplayLink?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// The island is the target, not the bars drawn on it.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        place(animated: false)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // The clock belongs to the display the window is on.
        stop()
        updateClock()
    }

    func stop() {
        clock?.invalidate()
        clock = nil
    }

    private func updateClock() {
        guard state.motion == .moving, window != nil else {
            stop()
            return
        }
        guard clock == nil else { return }

        let clock = displayLink(target: self, selector: #selector(tick))
        clock.preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: 48, preferred: 48)
        clock.add(to: .main, forMode: .common)
        self.clock = clock
    }

    @objc private func tick() {
        place(animated: false)
    }

    private func rebuild() {
        while bars.count > state.colors.count {
            bars.removeLast().removeFromSuperlayer()
            standing.removeLast()
        }
        while bars.count < state.colors.count {
            let bar = CALayer()
            bar.cornerRadius = Self.barWidth / 2
            layer?.addSublayer(bar)
            bars.append(bar)
            standing.append(0)
        }
        for (bar, color) in zip(bars, state.colors) {
            bar.backgroundColor = CGColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: 1)
        }
    }

    private func place(animated: Bool) {
        let scale = window?.backingScaleFactor ?? 2
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        CATransaction.setAnimationDuration(0.25)
        for (bar, height) in zip(bars.enumerated(), heights()) {
            // On whole pixels, or the ends of a two point bar blur as it moves.
            let height = max(Self.barWidth, (bounds.height * height * scale).rounded() / scale)
            bar.element.frame = CGRect(
                x: CGFloat(bar.offset) * (Self.barWidth + spacing),
                y: (bounds.height - height) / 2,
                width: Self.barWidth,
                height: height
            )
        }
        CATransaction.commit()
    }

    /// How long a bar takes to be most of the way to a new height.
    private static let easing: TimeInterval = 0.08

    private func heights() -> [Double] {
        switch state.motion {
        case .resting:
            standing = [Double](repeating: 0, count: bars.count)
        case .still:
            standing = bars.indices.map { PlaybackIndicator.level(of: $0, at: 0) }
        case .held:
            break
        case .moving:
            let now = CACurrentMediaTime()
            let target = sound?.heights(bars: bars.count)
                ?? bars.indices.map { PlaybackIndicator.level(of: $0, at: now) }
            // From wherever they stand, however long ago that was: they never
            // jump into place.
            let share = 1 - exp(-3 * min(now - lastTick, Self.easing / 3) / Self.easing)
            lastTick = now
            for index in standing.indices {
                standing[index] += (target[index] - standing[index]) * share
            }
        }
        return standing
    }
}
