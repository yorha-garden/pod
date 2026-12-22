import SwiftUI

/// The island once it is open.
///
/// A container rather than one combined element, because now there are
/// controls to land on, and each needs its own label and focus stop.
///
/// The island grows down out of the housing, so its top band is the housing
/// itself: nothing is laid out there, and the content starts below it.
struct ExpandedContentView: View {
    /// A level just changed, shown at the end of the bottom row.
    var level: LevelReading?
    let media: NowPlaying?
    var artwork: Artwork?
    let battery: BatteryStatus
    let style: IslandStyle
    let housingHeight: CGFloat
    var skip: SkipPull = .none
    @FocusState.Binding var focus: IslandFocus?
    let onCommand: (MediaCommand) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear
                .frame(height: housingHeight)
                .accessibilityHidden(true)

            details
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let media {
                HStack(spacing: 12) {
                    ArtworkView(artwork: artwork, size: 56, style: style)
                        .accessibilityElement()
                        .accessibilityAddTraits(.isImage)
                        .accessibilityLabel(media.artworkDescription)
                        .accessibilityHidden(artwork == nil)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(media.title)
                            .font(.headline)

                        if let artist = media.artist, !artist.isEmpty {
                            Text(artist)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    // Wraps and lets the island grow. A minimumScaleFactor would
                    // shrink the text instead, which is the wrong trade for
                    // anyone who set a larger size on purpose.
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(media.accessibilityDescription)

                    PlaybackIndicator(isPlaying: media.isPlaying, style: style)
                }

                MediaControlsView(
                    snapshot: media,
                    style: style,
                    skip: skip,
                    focus: $focus,
                    onCommand: onCommand
                )
            } else {
                Text("Nothing playing")
                    .font(.headline)
            }

            Divider()

            HStack(spacing: 8) {
                BatteryBadgeView(status: battery, style: style)

                Spacer(minLength: 0)

                if let level {
                    HStack(spacing: 8) {
                        Image(systemName: level.symbolName)
                            .imageScale(.small)
                        LevelBar(level: level, style: style)
                    }
                    .transition(.opacity)
                    .accessibilityElement()
                    .accessibilityLabel(level.accessibilityDescription)
                }
            }
            .animation(.easeInOut(duration: 0.15), value: level == nil)
        }
        .padding(.horizontal, 22)
        .padding(.top, 6)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }
}
