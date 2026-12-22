import SwiftUI

/// What has just been changed: its symbol, and its name.
struct LevelLabel: View {
    let level: LevelReading

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: level.symbolName)
                .imageScale(.small)
                // The widest speaker's width, so the name beside it holds
                // still as the waves come and go.
                .frame(width: 20)

            Text(level.name)
                .font(.callout)
                .lineLimit(1)
        }
    }
}

/// Where it has been changed to: a bar, and the same in figures.
struct LevelBar: View {
    let level: LevelReading
    let style: IslandStyle

    private static let width: CGFloat = 64

    var body: some View {
        HStack(spacing: 8) {
            Capsule()
                .fill(.primary.opacity(style.borderWidth > 0 ? 0.45 : 0.25))
                .overlay(alignment: .leading) {
                    Rectangle()
                        .frame(width: Self.width * level.fill)
                }
                .clipShape(Capsule())
                .frame(width: Self.width, height: 6)
                .animation(style.motion.levelSpring?.animation, value: level.fill)

            Text(level.value)
                .font(.caption)
                .monospacedDigit()
                // Room for the widest value, so the bar holds still.
                .frame(width: 38, alignment: .trailing)
        }
    }
}
