import SwiftUI

/// The track's cover, turning over like a card when it changes.
///
/// A plain note stands in while there is none. Under Reduce Motion the covers
/// cross-fade in place.
struct ArtworkView: View {
    let artwork: Artwork?
    let size: CGFloat
    /// Paused, the cover draws back and dims.
    let isPlaying: Bool
    let style: IslandStyle

    var body: some View {
        ZStack {
            face
                .id(artwork.map { ObjectIdentifier($0.image) })
                .transition(turn)
        }
        .frame(width: size, height: size)
        .animation(.easeInOut(duration: 0.4), value: artwork)
        .scaleEffect(isPlaying || !style.motion.allowsGeometryMorph ? 1 : 0.84)
        .opacity(isPlaying ? 1 : 0.57)
        .animation(style.motion.allowsGeometryMorph ? .spring(response: 0.4, dampingFraction: 0.8) : nil, value: isPlaying)
    }

    @ViewBuilder
    private var face: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)

        if let artwork {
            Image(decorative: artwork.image, scale: 1)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: size, height: size)
                .clipShape(shape)
        } else {
            shape
                .fill(.quaternary)
                .overlay {
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.5))
                        .foregroundStyle(.secondary)
                }
        }
    }

    /// The old cover turns edge-on in the first half, the new one from there.
    private var turn: AnyTransition {
        guard style.motion.allowsGeometryMorph else { return .opacity }
        return .asymmetric(
            insertion: .modifier(active: CardTurn(progress: -1), identity: CardTurn(progress: 0)),
            removal: .modifier(active: CardTurn(progress: 1), identity: CardTurn(progress: 0))
        )
    }
}

/// Half a turn about the vertical axis, seen only from the front.
private struct CardTurn: ViewModifier, Animatable {
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content
            .rotation3DEffect(.degrees(180 * progress), axis: (x: 0, y: 1, z: 0), perspective: 0.4)
            .opacity(abs(progress) < 0.5 ? 1 : 0)
    }
}
