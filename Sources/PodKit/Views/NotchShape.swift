import SwiftUI

/// The island's outline: the camera housing, grown.
///
/// A square top flush with the display's edge, continuous rounded corners at
/// the bottom, and at the top two concave ears that flare outward past the
/// frame — the curve where the bezel meets the housing — so the island reads
/// as part of the housing rather than a pill floating under it. Leave
/// `topCornerRadius` of room either side for the ears.
///
/// It is given its size rather than filling its frame, and hangs from the top
/// centre of whatever that frame is. The frame can then stay still while the
/// island changes size: a frame that resizes also moves, and SwiftUI may put
/// the move on a different spring from the size, which swings the island
/// sideways.
struct NotchShape: Shape {
    var topCornerRadius: CGFloat
    var bottomCornerRadius: CGFloat
    var size: CGSize

    init(_ metrics: NotchShapeMetrics, size: CGSize) {
        topCornerRadius = metrics.topCornerRadius
        bottomCornerRadius = metrics.bottomCornerRadius
        self.size = size
    }

    /// The radii and the size animate together, so the corners soften as the
    /// island opens on one and the same spring.
    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGSize.AnimatableData> {
        get { AnimatablePair(AnimatablePair(topCornerRadius, bottomCornerRadius), size.animatableData) }
        set {
            topCornerRadius = newValue.first.first
            bottomCornerRadius = newValue.first.second
            size.animatableData = newValue.second
        }
    }

    func path(in frame: CGRect) -> Path {
        let rect = CGRect(
            x: frame.midX - size.width / 2,
            y: frame.minY,
            width: size.width,
            height: size.height
        )
        guard rect.width > 0, rect.height > 0 else { return Path() }

        let radii = NotchShapeMetrics(
            topCornerRadius: topCornerRadius,
            bottomCornerRadius: bottomCornerRadius
        ).clamped(to: rect.size)

        var path = Path()
        path.addRoundedRect(
            in: rect,
            cornerRadii: RectangleCornerRadii(
                topLeading: 0,
                bottomLeading: radii.bottomCornerRadius,
                bottomTrailing: radii.bottomCornerRadius,
                topTrailing: 0
            ),
            style: .continuous
        )

        let ear = radii.topCornerRadius
        guard ear > 0 else { return path }

        // Each ear is the corner of a square beside the island that a rounded
        // square of the same size leaves uncovered: concave toward the island.
        let left = CGRect(x: rect.minX - 2 * ear, y: rect.minY, width: 2 * ear, height: 2 * ear)
        path.addPath(Path(left).subtracting(Path(
            roundedRect: left,
            cornerRadii: RectangleCornerRadii(topTrailing: ear),
            style: .continuous
        )))

        let right = CGRect(x: rect.maxX, y: rect.minY, width: 2 * ear, height: 2 * ear)
        path.addPath(Path(right).subtracting(Path(
            roundedRect: right,
            cornerRadii: RectangleCornerRadii(topLeading: ear),
            style: .continuous
        )))

        return path
    }
}
