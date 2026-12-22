import SwiftUI

/// A bar that can be dragged. It thickens under the pointer, to show that it
/// can.
struct IslandSlider: View {
    let value: Double
    let fill: Color
    /// The fill under the pointer and while dragged.
    let activeFill: Color
    let label: String
    let spokenValue: String
    /// How much one press of an arrow key or a VoiceOver swipe moves it.
    let step: Double
    let style: IslandStyle
    let pointer: IslandPointer
    /// Called with where it is dragged to, and whether it was let go there.
    let onDrag: (Double, Bool) -> Void

    @ViewState private var isHovered = false
    @ViewState private var dragged: Double?

    var body: some View {
        let isActive = isHovered || dragged != nil

        GeometryReader { geometry in
            Capsule()
                .fill(.white.opacity(style.borderWidth > 0 ? 0.35 : 0.14))
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(isActive ? activeFill : fill)
                        .frame(width: geometry.size.width * min(max(dragged ?? value, 0), 1))
                }
                .clipShape(Capsule())
                .frame(height: isActive ? 9 : 6)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { drag in
                            let latest = min(max(drag.location.x / geometry.size.width, 0), 1)
                            dragged = latest
                            onDrag(latest, false)
                        }
                        .onEnded { drag in
                            onDrag(min(max(drag.location.x / geometry.size.width, 0), 1), true)
                            dragged = nil
                        }
                )
        }
        .frame(height: 24)
        .modifier(PointerOver(pointer: pointer, isOver: $isHovered))
        .animation(style.motion.allowsGeometryMorph ? .spring(response: 0.25, dampingFraction: 1) : nil, value: isActive)
        .focusable()
        .onMoveCommand { direction in
            switch direction {
            case .left, .down: onDrag(max(value - step, 0), true)
            case .right, .up: onDrag(min(value + step, 1), true)
            @unknown default: break
            }
        }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(spokenValue)
        .accessibilityAdjustableAction { direction in
            onDrag(min(max(value + (direction == .increment ? step : -step), 0), 1), true)
        }
    }
}
