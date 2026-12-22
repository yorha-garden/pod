import CoreGraphics
import Foundation

/// Where the island sits on a display.
///
/// Pure geometry, deliberately free of AppKit, so placement can be tested
/// without a screen — including the cases that are awkward to reproduce by
/// hand: an external display with no camera housing, a housing wider than the
/// island, and content too large for the display it is on.
public struct NotchGeometry: Equatable, Sendable {
    /// The display's frame in AppKit coordinates, origin bottom-left.
    public let screenFrame: CGRect
    /// The camera housing's size. Zero on displays without one.
    public let housingSize: CGSize

    public init(screenFrame: CGRect, housingSize: CGSize = .zero) {
        self.screenFrame = screenFrame
        self.housingSize = housingSize
    }

    public var hasHousing: Bool {
        housingSize.width > 0 && housingSize.height > 0
    }

    /// The housing itself, centred on the display's top edge.
    public var housingRect: CGRect {
        guard hasHousing else { return .null }

        return CGRect(
            x: screenFrame.midX - housingSize.width / 2,
            y: screenFrame.maxY - housingSize.height,
            width: housingSize.width,
            height: housingSize.height
        )
    }

    /// The island's frame for a given content size.
    ///
    /// Derived from the content instead of a fixed constant, so the island
    /// grows when the user's text size does rather than clipping it — and
    /// clamped to the display, so it can never grow off-screen.
    public func frame(forContentOfSize content: CGSize, minimumWidth: CGFloat = 0) -> CGRect {
        let floorWidth = max(minimumWidth, housingSize.width)
        let width = min(max(content.width, floorWidth), screenFrame.width)
        let height = min(
            max(content.height, IslandStyle.hitTargetFloor),
            screenFrame.height
        )

        return CGRect(
            x: (screenFrame.midX - width / 2).rounded(),
            y: (screenFrame.maxY - height).rounded(),
            width: width.rounded(),
            height: height.rounded()
        )
    }

    // MARK: The island grows out of the housing

    /// How far the collapsed island hangs below the housing.
    public static let collapsedExtraHeight: CGFloat = 2

    /// How much wider the open island is than the housing it grows out of,
    /// and the narrowest it gets on a small housing.
    public static let expandedExtraWidth: CGFloat = 160
    public static let expandedMinimumWidth: CGFloat = 345
    /// How far the open island hangs below the housing, and the shortest it
    /// gets.
    public static let expandedExtraHeight: CGFloat = 142
    public static let expandedMinimumHeight: CGFloat = 175

    /// How wide a housing to imagine on a display without one, so the open
    /// content has something to grow out of there too.
    public static let imaginedHousingWidth: CGFloat = 140

    /// The size the open content starts at, as a fraction of its own: what it
    /// would be if it were as wide as the housing it grows out of.
    public var openContentStartingScale: CGFloat {
        let resting = hasHousing ? housingSize.width : Self.imaginedHousingWidth
        return resting / minimumIslandSize(for: .expanded(.hover)).width
    }

    // MARK: The blur behind the open island

    /// The blur's radius at its strongest. Barely there on purpose: it takes
    /// the edge off what is beside the island, and never reads as a panel of
    /// its own.
    public static let backdropBlurRadius: CGFloat = 2
    /// How far past the island the blur is gone.
    public static let backdropBlurReach: CGFloat = 80
    /// How far in from there it takes to reach full strength. Longer than the
    /// reach, so the blur is still building where it goes under the island.
    public static let backdropBlurFeather: CGFloat = 120

    /// The size of the blurred area behind an island of a given size. It hangs
    /// from the display's top edge like the island, so it only reaches past it
    /// at the sides and below.
    public func backdropBlurSize(behind island: CGSize) -> CGSize {
        CGSize(
            width: island.width + 2 * Self.backdropBlurReach,
            height: island.height + Self.backdropBlurReach
        )
    }

    /// The smallest the island is drawn in a state, before its content asks
    /// for more.
    ///
    /// Hidden, it is the housing exactly: a black shape where the display has
    /// no pixels, so nothing shows, but something is there to rest the pointer
    /// on. Collapsed, it is the housing's height and a sliver more: it stays
    /// out while music plays, so it must not hang into the window below. The
    /// display's edge above it makes up for the height, because the pointer
    /// cannot overshoot it. Without a housing it keeps the hit-target floor.
    /// Open, it is the housing grown outward.
    public func minimumIslandSize(for state: IslandState) -> CGSize {
        switch state {
        case .hidden:
            return housingSize
        case .collapsed:
            return CGSize(
                width: housingSize.width,
                height: hasHousing ? housingSize.height + Self.collapsedExtraHeight : IslandStyle.hitTargetFloor
            )
        case .expanded:
            return CGSize(
                width: max(housingSize.width + Self.expandedExtraWidth, Self.expandedMinimumWidth),
                height: max(housingSize.height + Self.expandedExtraHeight, Self.expandedMinimumHeight)
            )
        }
    }

    /// What the collapsed island is showing, which decides its size.
    public enum CollapsedContent: Equatable, Sendable {
        /// The cover and the playing bars.
        case nowPlaying
        /// The same, hanging down to name a new track.
        case peek
        /// A symbol and a word on one side, a figure on the other.
        case notice
    }

    /// How far each side reaches past the housing, by what it holds.
    private static func earWidth(for content: CollapsedContent) -> CGFloat {
        switch content {
        case .nowPlaying: 37
        case .peek: 47.5
        case .notice: 92
        }
    }

    /// How far the island hangs below the housing while it names a track.
    public static let peekExtraHeight: CGFloat = 44.5

    /// How much taller the open island is with its volume slider out.
    public static let volumeRowHeight: CGFloat = 32

    /// The room kept clear between the two sides. Without a housing there is
    /// nothing to clear, and the sides only need telling apart.
    public var collapsedGap: CGFloat {
        hasHousing ? housingSize.width : 60
    }

    /// The size the island is drawn at in a state: the size its morph springs
    /// toward.
    ///
    /// Given outright rather than measured from the content, so the island's
    /// frame itself interpolates between states instead of jumping to whatever
    /// the incoming content measures.
    public func islandSize(
        for state: IslandState,
        showing content: CollapsedContent = .nowPlaying,
        withVolume showsVolume: Bool = false
    ) -> CGSize {
        var size = minimumIslandSize(for: state)

        switch state {
        case .hidden:
            return size
        case .collapsed:
            size.width = collapsedGap + 2 * Self.earWidth(for: content)
            if content == .peek {
                size.height = housingSize.height + Self.peekExtraHeight
            }
        case .expanded:
            size.height += showsVolume ? Self.volumeRowHeight : 0
        }
        return CGSize(
            width: min(size.width, screenFrame.width),
            height: min(size.height, screenFrame.height)
        )
    }

    // MARK: The canvas the island morphs inside

    /// The canvas is never smaller than this, so ordinary growth never has to
    /// touch the windows.
    public static let minimumCanvasSize = CGSize(width: 640, height: 320)

    /// Room around the island for its shadow, its top ears, the hover lift and
    /// the blur behind it.
    public static let canvasMargin: CGFloat = backdropBlurReach

    /// The fixed frame both island panels share: centred on the display,
    /// hanging from its top edge, large enough for the island plus its margin
    /// and clamped to the display.
    ///
    /// The width keeps the display's parity, so the canvas — and the island
    /// centred in it — lands on the same centre line as the housing rather
    /// than half a point off it.
    public func canvasFrame(fitting island: CGSize) -> CGRect {
        let wanted = max(Self.minimumCanvasSize.width, island.width + 2 * Self.canvasMargin)
        let side = max(0, ((screenFrame.width - wanted) / 2).rounded(.down))
        let width = screenFrame.width - 2 * side
        let height = min(
            screenFrame.height,
            max(Self.minimumCanvasSize.height, island.height + Self.canvasMargin).rounded(.up)
        )

        return CGRect(
            x: screenFrame.minX + side,
            y: screenFrame.maxY - height,
            width: width,
            height: height
        )
    }

    /// Whether a canvas still has room for an island of this size.
    public func canvas(_ canvas: CGRect, fits island: CGSize) -> Bool {
        let needed = canvasFrame(fitting: island)
        return canvas.width >= needed.width && canvas.height >= needed.height
    }

    /// The part of `frame` hidden behind the physical camera housing.
    ///
    /// Readable content must never be laid out inside this rect. Returns
    /// `.null` on displays without a housing.
    public func occlusion(in frame: CGRect) -> CGRect {
        guard hasHousing else { return .null }

        let overlap = frame.intersection(housingRect)
        return overlap.isEmpty ? .null : overlap
    }

    /// Top inset that clears the housing for a given frame, in points.
    ///
    /// Zero where there is nothing to clear, so the same layout code works on
    /// an external display.
    public func topInsetClearingHousing(in frame: CGRect) -> CGFloat {
        let overlap = occlusion(in: frame)
        return overlap.isNull ? 0 : overlap.height
    }
}
