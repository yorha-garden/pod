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

/// A notice, laid against the island's two ends.
struct NoticeView: View {
    /// Nil once it is over. The last one stays drawn while it goes.
    let notice: IslandNotice?
    let media: NowPlaying?
    let style: IslandStyle
    let onExpand: () -> Void
    let onPressChange: (Bool) -> Void

    @ViewState private var last: IslandNotice?

    var body: some View {
        Button(action: onExpand) {
            Color.clear
                .overlay(alignment: .leading) {
                    if let latest {
                        NoticeLabel(notice: latest)
                            .padding(.leading, 7)
                    }
                }
                .overlay(alignment: .trailing) {
                    if let latest {
                        NoticeValue(notice: latest, style: style)
                            .padding(.trailing, 11.5)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(IslandPressButtonStyle(onPressChange: onPressChange))
        .accessibilityLabel(
            [latest?.accessibilityDescription, media?.accessibilityDescription]
                .compactMap(\.self)
                .joined(separator: ". ")
        )
        .accessibilityHint("Expands Pod. Control Option Space also works.")
        .onChange(of: notice, initial: true) { _, notice in
            if let notice {
                last = notice
            }
        }
    }

    private var latest: IslandNotice? {
        notice ?? last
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
                .fixedSize()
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
