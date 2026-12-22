import SwiftUI

/// Something the collapsed island says for a moment: a symbol and a word on one
/// side of the housing, a figure on the other.
enum IslandNotice: Equatable {
    case level(LevelReading)
    case battery(BatteryStatus)

    var accessibilityDescription: String {
        switch self {
        case let .level(level): level.accessibilityDescription
        case let .battery(battery): battery.accessibilityDescription
        }
    }
}

struct NoticeLabel: View {
    let notice: IslandNotice

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: symbol)
                .font(.system(size: symbolSize, weight: .medium))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 20, height: 20)

            Text(name)
                .font(.system(size: 12, weight: .medium))
                .kerning(0.1)
                .lineLimit(1)
        }
        .foregroundStyle(.white)
    }

    /// The sun is drawn wider than a speaker of the same size.
    private var symbolSize: CGFloat {
        if case let .level(level) = notice, level.kind == .brightness { return 11.5 }
        return 13.5
    }

    private var symbol: String {
        switch notice {
        case let .level(level): level.symbolName
        case let .battery(battery): battery.symbolName
        }
    }

    private var name: String {
        switch notice {
        case let .level(level): level.name
        case .battery: "Low Battery"
        }
    }
}

struct NoticeValue: View {
    let notice: IslandNotice
    let style: IslandStyle

    var body: some View {
        switch notice {
        case let .level(level):
            HStack(spacing: 8) {
                LevelBar(level: level, style: style)
                figure(level.value)
                    .contentTransition(.numericText(value: Double(level.percent)))
                    .animation(style.motion.allowsGeometryMorph ? .spring(response: 0.5, dampingFraction: 1) : nil, value: level)
            }
            .frame(width: 68)
        case let .battery(battery):
            figure("\(battery.percentage)%")
        }
    }

    private func figure(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .kerning(0.1)
            .monospacedDigit()
            .foregroundStyle(.white.opacity(0.85))
            .fixedSize()
    }
}
