import SwiftUI

/// A level's bar: white for the sound, and for the display a light that gains
/// strength toward its end.
struct LevelBar: View {
    let level: LevelReading
    let style: IslandStyle

    var body: some View {
        GeometryReader { geometry in
            Capsule()
                .fill(.white.opacity(style.borderWidth > 0 ? 0.4 : level.kind == .brightness ? 0.13 : 0.2))
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(fill)
                        .frame(width: geometry.size.width * level.fill)
                }
                .clipShape(Capsule())
                .background(alignment: .leading) {
                    if level.kind == .brightness {
                        Capsule()
                            .fill(.white.opacity(0.25))
                            .frame(width: geometry.size.width * level.fill)
                            .blur(radius: 4)
                    }
                }
        }
        .frame(height: 4.75)
        .animation(style.motion.levelSpring?.animation, value: level.fill)
    }

    private var fill: LinearGradient {
        // Under Increase Contrast the display's bar is as plain as the other.
        let start = level.kind == .brightness && style.borderWidth == 0 ? 0.3 : 1
        let end = level.kind == .brightness && style.borderWidth == 0 ? 0.45 + 0.4 * level.fill : 1
        return LinearGradient(
            colors: [.white.opacity(start), .white.opacity(end)],
            startPoint: .leading,
            endPoint: .trailing
        )
    }
}
