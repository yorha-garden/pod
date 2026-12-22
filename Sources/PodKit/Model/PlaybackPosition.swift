import Foundation

/// How far into the track playback is.
///
/// Players report this only when asked, so it is kept as one reading and the
/// time it was taken, and worked out from there while the music plays on.
public struct PlaybackPosition: Equatable, Sendable {
    public var elapsed: TimeInterval
    public var duration: TimeInterval
    public var isPlaying: Bool
    public var takenAt: Date

    public init(elapsed: TimeInterval, duration: TimeInterval, isPlaying: Bool, takenAt: Date) {
        self.elapsed = elapsed
        self.duration = duration
        self.isPlaying = isPlaying
        self.takenAt = takenAt
    }

    public func elapsed(at date: Date) -> TimeInterval {
        let passed = isPlaying ? date.timeIntervalSince(takenAt) : 0
        return min(max(elapsed + passed, 0), duration)
    }

    /// The same track paused or resumed at `date`, before the player has said
    /// so itself.
    public func playing(_ isPlaying: Bool, at date: Date) -> PlaybackPosition {
        PlaybackPosition(elapsed: elapsed(at: date), duration: duration, isPlaying: isPlaying, takenAt: date)
    }

    /// `2:38`, or `1:02:38` for something long.
    public static func label(_ time: TimeInterval) -> String {
        let seconds = Int(max(time, 0))
        let (hours, minutes) = (seconds / 3600, seconds / 60 % 60)
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, seconds % 60)
            : String(format: "%d:%02d", minutes, seconds % 60)
    }
}
