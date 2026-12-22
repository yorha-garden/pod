import SwiftUI

/// The island at a glance: the housing, widened, with something either side.
///
/// While music plays that is the cover and the playing bars; for a moment it is
/// a notice instead. One button with one sentence: a screen reader hears what
/// the machine is doing rather than stepping through unlabelled fragments, and
/// a click or VoiceOver's press expands it.
struct CollapsedContentView: View {
    let notice: IslandNotice?
    let media: NowPlaying?
    var artwork: Artwork?
    let isPeeking: Bool
    let isLifted: Bool
    let style: IslandStyle
    let size: CGSize
    /// The room kept clear between the two sides.
    let gap: CGFloat
    var skip: SkipPull = .none
    let pointer: IslandPointer
    let onExpand: () -> Void
    var onPressChange: (Bool) -> Void = { _ in }
    let onCommand: (MediaCommand) -> Void

    @ViewState private var isOverIndicator = false

    var body: some View {
        Button(action: onExpand) {
            Color.clear
                .overlay(alignment: .top) {
                    if let notice {
                        noticeRow(notice)
                    } else {
                        music
                    }
                }
                // The whole island is the target, not just what is drawn.
                .contentShape(Rectangle())
        }
        .buttonStyle(IslandPressButtonStyle(onPressChange: onPressChange))
        .accessibilityLabel(summary)
        .accessibilityHint("Expands Pod. Control Option Space also works.")
        .overlay(alignment: .topTrailing) {
            if notice == nil, media != nil, !isPeeking {
                playPause
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private func noticeRow(_ notice: IslandNotice) -> some View {
        HStack(spacing: 0) {
            NoticeLabel(notice: notice)
                .padding(.leading, 7)
            Spacer(minLength: gap)
            NoticeValue(notice: notice, style: style)
                .padding(.trailing, 11.5)
        }
        .frame(height: size.height)
    }

    // MARK: Music

    /// Where the cover and the bars sit, as distances of their centres from
    /// the housing's side and the display's edge.
    private struct Placement {
        var coverSize: CGFloat
        var cover: CGPoint
        var barScale: CGFloat
        var bars: CGPoint
    }

    private var placement: Placement {
        if isPeeking {
            return Placement(coverSize: 28, cover: CGPoint(x: 24, y: 25.5), barScale: 1.16, bars: CGPoint(x: 27.75, y: 22.75))
        }
        let middle = size.height / 2
        if isLifted {
            return Placement(
                coverSize: 23,
                cover: CGPoint(x: 28, y: middle + 2.75),
                barScale: 1.12,
                bars: CGPoint(x: 27.5, y: middle + 2.75)
            )
        }
        return Placement(coverSize: 20, cover: CGPoint(x: 20, y: middle), barScale: 1, bars: CGPoint(x: 20, y: middle))
    }

    private var music: some View {
        let placement = placement
        let isPlaying = media?.isPlaying ?? false

        return ZStack(alignment: .top) {
            ArtworkView(artwork: artwork, size: placement.coverSize, isPlaying: isPlaying || media == nil, style: style)
                .modifier(SkipCue(command: .previous, skip: skip, style: style))
                .offset(x: -(gap / 2 + placement.cover.x), y: placement.cover.y - placement.coverSize / 2)

            if media != nil {
                PlaybackIndicator(isPlaying: isPlaying, bars: 5, spacing: 1.5, height: 12, tint: artwork?.tint, style: style)
                    .scaleEffect(placement.barScale)
                    .opacity(isOverIndicator ? 0 : 1)
                    .modifier(SkipCue(command: .next, skip: skip, style: style))
                    .offset(x: gap / 2 + placement.bars.x, y: placement.bars.y - 6)
            }

            if isPeeking, let media {
                trackName(media)
                    .offset(y: 52.5)
                    .transition(.opacity.combined(with: .modifier(active: Blurred(radius: 8), identity: Blurred(radius: 0))))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func trackName(_ media: NowPlaying) -> some View {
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
        .frame(width: size.width, height: 16)
    }

    /// Over the bars, the pointer finds a button in their place. A shortcut
    /// for the pointer only: the same button is in the open island, where the
    /// keyboard and VoiceOver reach it.
    private var playPause: some View {
        let isPlaying = media?.isPlaying ?? false

        return Button {
            onCommand(isPlaying ? .pause : .play)
        } label: {
            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: 14, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(.white.opacity(0.9))
                .shadow(color: .white.opacity(0.7), radius: 9)
                .opacity(isOverIndicator ? 1 : 0)
                .offset(x: isLifted ? 7.5 : 0, y: isLifted ? 2.75 : 0)
                .frame(width: (size.width - gap) / 2, height: size.height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .modifier(PointerOver(pointer: pointer, isOver: $isOverIndicator))
        .animation(.easeOut(duration: 0.15), value: isOverIndicator)
        .accessibilityHidden(true)
    }

    private var summary: String {
        [notice?.accessibilityDescription, media?.accessibilityDescription ?? "Nothing playing"]
            .compactMap(\.self)
            .joined(separator: ". ")
    }
}

private struct Blurred: ViewModifier {
    let radius: CGFloat

    func body(content: Content) -> some View {
        content.blur(radius: radius)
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
