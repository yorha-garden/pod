import SwiftUI

/// Where the pointer is on the island, in the canvas's coordinates, or nil
/// while it is elsewhere.
///
/// Shared with the controls so each can light up under it. SwiftUI's own hover
/// is not used: it depends on the window being the key one, and the island's
/// never is while the pointer is what opened it.
@MainActor
public final class IslandPointer: ObservableObject {
    @Published public var location: CGPoint?

    public init() {}
}

/// Tells a view whether the pointer is over it. Only this modifier follows the
/// pointer, so moving it does not redraw the island.
struct PointerOver: ViewModifier {
    @ObservedObject var pointer: IslandPointer
    @Binding var isOver: Bool
    @ViewState private var frame: CGRect = .null

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { frame in
                self.frame = frame
                update(pointer.location, frame)
            }
            .onChange(of: pointer.location) { _, location in
                update(location, frame)
            }
    }

    private func update(_ location: CGPoint?, _ frame: CGRect) {
        let latest = location.map(frame.contains) ?? false
        if latest != isOver {
            isOver = latest
        }
    }
}
