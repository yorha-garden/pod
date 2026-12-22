import SwiftUI

/// Where the keyboard focus can land inside the island.
public enum IslandFocus: Hashable, Sendable {
    case shuffle
    case previous
    case playPause
    case next
    case output
}

/// Shuffle, the transport, and the output.
///
/// Each one is a real button with a spoken label, its own focus stop, and a
/// tile at the accessibility floor that lights up under the pointer.
struct MediaControlsView: View {
    let isPlaying: Bool
    /// Nil while the player has not said, when there is nothing to toggle.
    let isShuffling: Bool?
    let outputSymbol: String
    let showsVolume: Bool
    let isEnabled: Bool
    let style: IslandStyle
    var skip: SkipPull = .none
    let pointer: IslandPointer
    @FocusState.Binding var focus: IslandFocus?
    let onCommand: (MediaCommand) -> Void
    let onToggleVolume: () -> Void

    var body: some View {
        HStack(spacing: 23) {
            tile(.shuffle, symbol: "shuffle", size: 17.5, label: "Shuffle", isMinor: isShuffling != true) {
                onCommand(.toggleShuffle)
            }
            .accessibilityValue(isShuffling == true ? "On" : "Off")
            .disabled(!isEnabled || isShuffling == nil)

            tile(.previous, symbol: "backward.fill", size: 19, label: "Previous track", offset: lean(.previous)) {
                onCommand(.previous)
            }
            .disabled(!isEnabled)

            tile(
                .playPause,
                symbol: isPlaying ? "pause.fill" : "play.fill",
                size: 29.5,
                label: isPlaying ? "Pause" : "Play"
            ) {
                onCommand(isPlaying ? .pause : .play)
            }
            .disabled(!isEnabled)

            tile(.next, symbol: "forward.fill", size: 19, label: "Next track", offset: lean(.next)) {
                onCommand(.next)
            }
            .disabled(!isEnabled)

            tile(.output, symbol: outputSymbol, size: 18, label: "Volume", isMinor: true, isLit: showsVolume) {
                onToggleVolume()
            }
            .accessibilityValue(showsVolume ? "Shown" : "Hidden")
        }
    }

    /// A swipe leans the button it stands for in the direction it points.
    private func lean(_ command: MediaCommand) -> CGFloat {
        guard command == skip.command, style.motion.allowsGeometryMorph else { return 0 }
        return 3.5 * skip.progress * (command == .next ? 1 : -1)
    }

    private func tile(
        _ stop: IslandFocus,
        symbol: String,
        size: CGFloat,
        label: String,
        isMinor: Bool = false,
        isLit: Bool = false,
        offset: CGFloat = 0,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: isMinor ? .medium : .regular))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(.white.opacity(isMinor ? (style.borderWidth > 0 ? 0.8 : 0.45) : 1))
                .offset(x: offset)
                .animation(style.motion.skipSpring(for: skip)?.animation, value: skip)
        }
        .buttonStyle(IslandTileStyle(isLit: isLit, style: style, pointer: pointer))
        // Explicit, so Tab reaches the controls whether or not the user has
        // switched on Full Keyboard Access.
        .focusable()
        .focused($focus, equals: stop)
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isButton)
    }
}

/// A 48 by 46 point tile that comes up behind the symbol under the pointer,
/// and a symbol that gives a little under a press.
private struct IslandTileStyle: ButtonStyle {
    let isLit: Bool
    let style: IslandStyle
    let pointer: IslandPointer

    func makeBody(configuration: Configuration) -> some View {
        Tile(configuration: configuration, isLit: isLit, style: style, pointer: pointer)
    }

    private struct Tile: View {
        let configuration: Configuration
        let isLit: Bool
        let style: IslandStyle
        let pointer: IslandPointer

        @ViewState private var isHovered = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            let isShown = isEnabled && (isHovered || isLit)
            let moves = style.motion.allowsGeometryMorph

            configuration.label
                .scaleEffect(configuration.isPressed && moves ? 0.8 : 1)
                .opacity(isEnabled ? 1 : 0.4)
                .frame(width: 48, height: 46)
                .background {
                    RoundedRectangle(cornerRadius: 17, style: .continuous)
                        .fill(.white.opacity(style.borderWidth > 0 ? 0.25 : 0.1))
                        .scaleEffect(isShown || !moves ? 1 : 0.8)
                        .opacity(isShown ? 1 : 0)
                }
                .contentShape(Rectangle())
                .modifier(PointerOver(pointer: pointer, isOver: $isHovered))
                .animation(.spring(response: 0.3, dampingFraction: 0.8), value: isShown)
                .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
        }
    }
}
