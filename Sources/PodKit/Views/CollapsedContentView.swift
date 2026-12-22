import SwiftUI

/// The island at a glance: the housing, widened, with the cover on one side and
/// the playing bars on the other.
///
/// One button with one sentence: a screen reader hears what the machine is
/// doing rather than stepping through unlabelled fragments, and a click or
/// VoiceOver's press expands it.
struct CollapsedContentView: View {
    let media: NowPlaying?
    var artwork: Artwork?
    let isPeeking: Bool
    let isLifted: Bool
    let style: IslandStyle
    /// How far each side reaches past the housing.
    let earWidth: CGFloat
    var skip: SkipPull = .none
    let pointer: IslandPointer
    let onExpand: () -> Void
    var onPressChange: (Bool) -> Void = { _ in }
    let onCommand: (MediaCommand) -> Void

    @ViewState private var isOverIndicator = false

    private var isPlaying: Bool {
        media?.isPlaying ?? false
    }

    var body: some View {
        Button(action: onExpand) {
            Color.clear
                .overlay(alignment: .leading) { cover }
                .overlay(alignment: .trailing) { indicator }
                .overlay(alignment: .top) {
                    if isPeeking, let media {
                        TrackName(media: media)
                            .padding(.top, 52.5)
                            .transition(.modifier(active: Unfocused(isActive: true), identity: Unfocused(isActive: false)))
                    }
                }
                // The whole island is the target, not just what is drawn.
                .contentShape(Rectangle())
        }
        .buttonStyle(IslandPressButtonStyle(onPressChange: onPressChange))
        .accessibilityLabel(media?.accessibilityDescription ?? "Nothing playing")
        .accessibilityHint("Expands Pod. Control Option Space also works.")
        .overlay(alignment: .trailing) {
            if media != nil, !isPeeking {
                playPause
            }
        }
    }

    // The cover and the bars lie against the island's ends, halfway down it,
    // and so go wherever the island's edges go. Lifted, the surface reaches past
    // the island and they move out with it; naming a track, they stay up beside
    // the housing.

    private var cover: some View {
        let size: CGFloat = isPeeking ? 28 : isLifted ? 23 : 20

        // Drawn at the largest size and scaled, so it is one picture growing
        // and not a new layout on every frame.
        return ArtworkView(artwork: artwork, size: 28, isPlaying: isPlaying || media == nil, style: style)
            .scaleEffect(size / 28)
            .modifier(SkipCue(command: .previous, skip: skip, style: style))
            .frame(width: 20, height: 20)
            .padding(.leading, isPeeking ? 13.5 : 7)
            .offset(liftOffset(-8))
            .offset(y: isPeeking ? -15.5 : 0)
    }

    @ViewBuilder
    private var indicator: some View {
        if media != nil {
            PlaybackIndicator(isPlaying: isPlaying, bars: 5, spacing: 1.5, height: 12, tint: artwork?.tint, style: style)
                .scaleEffect(isPeeking ? 1.16 : isLifted ? 1.12 : 1)
                .opacity(isOverIndicator ? 0 : 1)
                .modifier(SkipCue(command: .next, skip: skip, style: style))
                .padding(.trailing, isPeeking ? 11.5 : 9)
                .offset(liftOffset(7.5))
                .offset(y: isPeeking ? -18.25 : 0)
        }
    }

    private func liftOffset(_ x: CGFloat) -> CGSize {
        isLifted && !isPeeking ? CGSize(width: x, height: 2.75) : .zero
    }

    /// Over the bars, the pointer finds a button in their place. A shortcut
    /// for the pointer only: the same button is in the open island, where the
    /// keyboard and VoiceOver reach it.
    private var playPause: some View {
        Button {
            onCommand(isPlaying ? .pause : .play)
        } label: {
            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: 14, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(.white.opacity(0.9))
                .shadow(color: .white.opacity(0.7), radius: 9)
                .opacity(isOverIndicator ? 1 : 0)
                .offset(liftOffset(7.5))
                .frame(width: earWidth)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .modifier(PointerOver(pointer: pointer, isOver: $isOverIndicator))
        .animation(.easeOut(duration: 0.15), value: isOverIndicator)
        .accessibilityHidden(true)
    }
}

/// A new track, by name, under the housing.
private struct TrackName: View {
    let media: NowPlaying

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "music.note")
                .foregroundStyle(.white.opacity(0.35))

            Text(media.title)
                .layoutPriority(1)

            if let artist = media.artist, !artist.isEmpty {
                Circle()
                    .frame(width: 2.5, height: 2.5)
                    .opacity(0.6)
                Text(artist)
            }
        }
        .kerning(0.1)
        .lineLimit(1)
        .foregroundStyle(.white.opacity(0.62))
        .font(.system(size: 13, weight: .medium))
        .padding(.horizontal, 20)
        .frame(height: 16)
    }
}

/// Out of focus and not quite there, for text that comes and goes in place.
private struct Unfocused: ViewModifier {
    let isActive: Bool

    func body(content: Content) -> some View {
        content
            .blur(radius: isActive ? 8 : 0)
            .opacity(isActive ? 0 : 1)
    }
}

/// While a sideways swipe is under way, trades one side's content for the sign
/// of what letting go will do. Dim until it is far enough along to do it.
private struct SkipCue: ViewModifier {
    let command: MediaCommand
    let skip: SkipPull
    let style: IslandStyle

    private var progress: CGFloat {
        skip.command == command ? skip.progress : 0
    }

    func body(content: Content) -> some View {
        content
            .opacity(1 - progress)
            .overlay {
                Image(systemName: command == .next ? "forward.fill" : "backward.fill")
                    .foregroundStyle(skip.isArmed ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                    .frame(width: 20, height: 20)
                    .blur(radius: style.motion.allowsGeometryMorph ? 10 * max(0, 0.9 - progress) : 0)
                    .opacity(progress)
                    .accessibilityHidden(true)
            }
            .animation(style.motion.skipSpring(for: skip)?.animation, value: skip)
    }
}
