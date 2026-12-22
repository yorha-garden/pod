import SwiftUI

extension EnvironmentValues {
    /// Off for the backdrop's copy of the island, which is laid out but never
    /// seen, so it does not redraw thirty times a second for nobody.
    var animatesPlayback: Bool {
        get { self[AnimatesPlaybackKey.self] }
        set { self[AnimatesPlaybackKey.self] = newValue }
    }
}

/// Spelled out, because the `@Entry` macro only ships with full Xcode.
private struct AnimatesPlaybackKey: EnvironmentKey {
    static let defaultValue = true
}

/// Whether the music is on: bars that move while it plays and settle into a
/// row of dots while it does not, turning from grey into the cover's colour.
///
/// The bars move on their own, not with the sound: Pod does not listen to it.
/// Under Reduce Motion they hold still at different heights.
struct PlaybackIndicator: View {
    let isPlaying: Bool
    let bars: Int
    let spacing: CGFloat
    let height: CGFloat
    let tint: Artwork.Tint?
    let style: IslandStyle

    @Environment(\.animatesPlayback) private var animatesPlayback

    private var moves: Bool {
        isPlaying && animatesPlayback && style.motion.allowsGeometryMorph
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !moves)) { context in
            HStack(spacing: spacing) {
                ForEach(0..<bars, id: \.self) { index in
                    Capsule()
                        .fill(color(of: index))
                        .frame(width: 2, height: barHeight(of: index, at: context.date.timeIntervalSinceReferenceDate))
                }
            }
        }
        .frame(height: height)
        .animation(style.motion.allowsGeometryMorph ? .easeOut(duration: 0.25) : nil, value: isPlaying)
        .accessibilityHidden(true)
    }

    private func barHeight(of index: Int, at time: TimeInterval) -> CGFloat {
        guard isPlaying else { return 2 }
        return max(2, height * Self.level(of: index, at: moves ? time : 0))
    }

    private func color(of index: Int) -> Color {
        let grey = Artwork.Tint(red: 0.44, green: 0.44, blue: 0.44)
        let tint = tint ?? grey
        let amount = Double(index) / Double(max(bars - 1, 1))
        return Color(
            red: grey.red + (tint.red - grey.red) * amount,
            green: grey.green + (tint.green - grey.green) * amount,
            blue: grey.blue + (tint.blue - grey.blue) * amount
        )
    }

    /// Two waves of unrelated speed for each bar, so the pattern never seems
    /// to repeat. Between 0.25 and 1.
    static func level(of bar: Int, at time: TimeInterval) -> Double {
        let phase = Double(bar) * 1.7
        let wave = sin(time * 6.1 + phase) * 0.6 + sin(time * 9.7 + phase * 2.3) * 0.4
        return 0.625 + 0.375 * wave
    }
}
