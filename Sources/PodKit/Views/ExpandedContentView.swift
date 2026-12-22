import SwiftUI

/// The island once it is open: the track, where it is, and its controls.
///
/// A container rather than one combined element, because now there are
/// controls to land on, and each needs its own label and focus stop. The cover
/// and the names sit either side of the housing's lower edge; nothing readable
/// is laid out behind it.
struct ExpandedContentView: View {
    let media: NowPlaying?
    var artwork: Artwork?
    let position: PlaybackPosition?
    let isShuffling: Bool?
    /// A level just changed, which borrows the volume's row.
    let level: LevelReading?
    let volume: Double?
    let outputSymbol: String
    let showsVolume: Bool
    let style: IslandStyle
    var skip: SkipPull = .none
    let pointer: IslandPointer
    @FocusState.Binding var focus: IslandFocus?
    let onCommand: (MediaCommand) -> Void
    let onVolume: (Double) -> Void
    let onToggleVolume: () -> Void

    var body: some View {
        ZStack(alignment: .top) {
            header
                .padding(.horizontal, 18)
                .padding(.top, 18)

            TimeRow(position: position, tint: artwork?.tint, style: style, pointer: pointer) {
                onCommand(.seek($0))
            }
            .padding(.horizontal, 21.5)
            .padding(.top, 82)

            MediaControlsView(
                isPlaying: media?.isPlaying ?? false,
                isShuffling: isShuffling,
                outputSymbol: outputSymbol,
                showsVolume: showsVolume,
                isEnabled: media != nil,
                style: style,
                skip: skip,
                pointer: pointer,
                focus: $focus,
                onCommand: onCommand,
                onToggleVolume: onToggleVolume
            )
            .padding(.top, 112)

            if showsVolume {
                volumeRow
                    .padding(.top, 164)
                    .transition(.opacity)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 16) {
            ArtworkView(artwork: artwork, size: 56, isPlaying: media?.isPlaying ?? true, style: style)
                .accessibilityElement()
                .accessibilityAddTraits(.isImage)
                .accessibilityLabel(media?.artworkDescription ?? "")
                .accessibilityHidden(artwork == nil)

            VStack(alignment: .leading, spacing: 0) {
                Text(media?.title ?? "Nothing playing")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)

                if let artist = media?.artist, !artist.isEmpty {
                    Text(artist)
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(style.borderWidth > 0 ? 0.8 : 0.5))
                }
            }
            .lineLimit(1)
            .padding(.top, 23)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(media?.accessibilityDescription ?? "Nothing playing")

            if let media {
                PlaybackIndicator(isPlaying: media.isPlaying, bars: 6, spacing: 2, height: 14, tint: artwork?.tint, style: style)
                    .padding(.top, 21)
                    .padding(.trailing, 6.5)
            }
        }
    }

    private var volumeRow: some View {
        let isDisplay = level?.kind == .brightness
        let value = level?.fill ?? volume ?? 0

        return HStack(spacing: 0) {
            Image(systemName: isDisplay ? "sun.min.fill" : "speaker.fill")
                .frame(width: 20)
                .padding(.trailing, 7.5)

            IslandSlider(
                value: value,
                fill: .white.opacity(0.46),
                activeFill: .white,
                label: isDisplay ? "Brightness" : "Volume",
                spokenValue: "\(Int((value * 100).rounded())) percent",
                step: 1 / 16,
                style: style,
                pointer: pointer
            ) { value, _ in
                onVolume(value)
            }
            .disabled(isDisplay)

            Image(systemName: isDisplay ? "sun.max.fill" : "speaker.wave.2.fill")
                .frame(width: 20)
                .padding(.leading, 8.5)
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(.white.opacity(0.5))
        .padding(.horizontal, 28.5)
    }
}

/// The time gone, a bar to drag, and the time left.
private struct TimeRow: View {
    let position: PlaybackPosition?
    let tint: Artwork.Tint?
    let style: IslandStyle
    let pointer: IslandPointer
    let onSeek: (TimeInterval) -> Void

    @Environment(\.animatesPlayback) private var animatesPlayback
    /// Where it is being dragged to, so the times follow the drag.
    @ViewState private var sought: TimeInterval?

    var body: some View {
        TimelineView(.animation(
            minimumInterval: 0.25,
            paused: !(position?.isPlaying ?? false) || !animatesPlayback
        )) { context in
            row(elapsed: sought ?? position?.elapsed(at: context.date) ?? 0, duration: position?.duration ?? 0)
        }
    }

    private func row(elapsed: TimeInterval, duration: TimeInterval) -> some View {
        HStack(spacing: 0) {
            time(position == nil ? "–:––" : PlaybackPosition.label(elapsed))
                .frame(minWidth: 31.5, alignment: .leading)

            IslandSlider(
                value: duration > 0 ? elapsed / duration : 0,
                fill: color,
                activeFill: color,
                label: "Position in track",
                spokenValue: "\(PlaybackPosition.label(elapsed)) of \(PlaybackPosition.label(duration))",
                step: duration > 0 ? min(5 / duration, 1) : 0,
                style: style,
                pointer: pointer
            ) { fraction, isOver in
                guard duration > 0 else { return }
                sought = isOver ? nil : fraction * duration
                if isOver {
                    onSeek(fraction * duration)
                }
            }

            time(position == nil ? "–:––" : "-" + PlaybackPosition.label(duration - elapsed))
                .frame(minWidth: 36.5, alignment: .trailing)
        }
        .disabled(position == nil)
    }

    private var color: Color {
        guard let tint else { return .white.opacity(0.5) }
        return Color(red: tint.red, green: tint.green, blue: tint.blue)
    }

    private func time(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .monospacedDigit()
            .fixedSize()
            .foregroundStyle(.white.opacity(style.borderWidth > 0 ? 0.8 : 0.47))
            .accessibilityHidden(true)
    }
}
