import Foundation

/// A level the user has just changed, as a fraction of its full range.
public struct LevelReading: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case volume(isMuted: Bool)
        case brightness
    }

    public var kind: Kind
    /// Whole percent, 0 to 100: what is shown and spoken, so two readings that
    /// look the same are the same.
    public var percent: Int

    public init(_ kind: Kind, fraction: Double) {
        self.kind = kind
        self.percent = Int((min(max(fraction, 0), 1) * 100).rounded())
    }

    /// How much of the bar is filled. Muted sound has no level to show.
    public var fill: Double {
        kind == .volume(isMuted: true) ? 0 : Double(percent) / 100
    }

    /// What the island calls it. Spoken, it is the fuller "Volume" or
    /// "Brightness": without the bar beside it, "Display 40" says little.
    public var name: String {
        switch kind {
        case .volume: "Sound"
        case .brightness: "Display"
        }
    }

    /// What stands beside the bar.
    public var value: String {
        kind == .volume(isMuted: true) ? "0" : "\(percent)"
    }

    public var symbolName: String {
        switch kind {
        case .volume(isMuted: true): "speaker.slash.fill"
        case .volume where percent == 0: "speaker.fill"
        case .volume where percent <= 50: "speaker.wave.1.fill"
        case .volume: "speaker.wave.2.fill"
        case .brightness: "sun.max.fill"
        }
    }

    public var accessibilityDescription: String {
        switch kind {
        case .volume(isMuted: true): "Volume muted"
        case .volume: "Volume \(percent) percent"
        case .brightness: "Brightness \(percent) percent"
        }
    }

    var event: SystemEvent {
        switch kind {
        case .volume: .volumeChanged
        case .brightness: .brightnessChanged
        }
    }
}
