import SwiftUI

extension EnvironmentValues {
    /// Off for the copies of the island that are laid out but never seen, so
    /// they do not redraw thirty times a second for nobody.
    var animatesPlayback: Bool {
        get { self[AnimatesPlaybackKey.self] }
        set { self[AnimatesPlaybackKey.self] = newValue }
    }
}

/// Spelled out, because the `@Entry` macro only ships with full Xcode.
private struct AnimatesPlaybackKey: EnvironmentKey {
    static let defaultValue = true
}

/// Whether the music is on: bars that move while it plays, a pause sign while
/// it does not.
///
/// The bars move on their own, not with the sound: Pod does not listen to it.
/// Under Reduce Motion they are a still waveform.
struct PlaybackIndicator: View {
    let isPlaying: Bool
    let style: IslandStyle

    @Environment(\.animatesPlayback) private var animatesPlayback

    var body: some View {
        Group {
            if !isPlaying {
                Image(systemName: "pause.fill")
                    .imageScale(.small)
            } else if !style.motion.allowsGeometryMorph {
                Image(systemName: "waveform")
                    .imageScale(.small)
            } else {
                TimelineView(.animation(minimumInterval: 1 / 30, paused: !animatesPlayback)) { context in
                    bars(at: context.date.timeIntervalSinceReferenceDate)
                }
            }
        }
        .frame(width: 18, height: 14)
        .accessibilityHidden(true)
    }

    private func bars(at time: TimeInterval) -> some View {
        HStack(spacing: 2) {
            ForEach(0..<4, id: \.self) { index in
                Capsule()
                    .frame(width: 2.5, height: 14 * Self.level(of: index, at: time))
            }
        }
    }

    /// Two waves of unrelated speed for each bar, so the pattern never seems
    /// to repeat. Between 0.25 and 1.
    static func level(of bar: Int, at time: TimeInterval) -> Double {
        let phase = Double(bar) * 1.7
        let wave = sin(time * 6.1 + phase) * 0.6 + sin(time * 9.7 + phase * 2.3) * 0.4
        return 0.625 + 0.375 * wave
    }
}
