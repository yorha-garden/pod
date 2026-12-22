import Foundation

/// A music player Pod can follow and control.
///
/// Both announce every change of track or state to any app that listens, and
/// both take commands as Apple events. Neither route is private.
public enum MusicPlayer: CaseIterable, Hashable, Sendable {
    case music
    case spotify

    public var bundleIdentifier: String {
        switch self {
        case .music: "com.apple.Music"
        case .spotify: "com.spotify.client"
        }
    }

    /// The distributed notification the player posts when anything changes.
    public var changeNotification: Notification.Name {
        switch self {
        case .music: Notification.Name("com.apple.Music.playerInfo")
        case .spotify: Notification.Name("com.spotify.client.PlaybackStateChanged")
        }
    }

    /// What a change notification says is on, or nil when the player stopped.
    public static func track(from info: [AnyHashable: Any]) -> NowPlaying? {
        guard
            let state = info["Player State"] as? String, state != "Stopped",
            let title = info["Name"] as? String, !title.isEmpty
        else {
            return nil
        }
        return NowPlaying(title: title, artist: info["Artist"] as? String, isPlaying: state == "Playing")
    }
}

/// Which player the island follows when more than one has something on.
///
/// The one that most recently started playing. A player that is only paused
/// never takes the island from one that is playing, and when the followed
/// player pauses while another plays on, the island moves to the other.
public struct PlayerBoard: Equatable, Sendable {
    public private(set) var followed: MusicPlayer?
    private var tracks: [MusicPlayer: NowPlaying] = [:]

    public init() {}

    public var current: NowPlaying? {
        followed.flatMap { tracks[$0] }
    }

    /// - Parameter track: what the player has on, or nil when it stopped or quit.
    public mutating func report(_ track: NowPlaying?, from player: MusicPlayer) {
        tracks[player] = track

        if track?.isPlaying == true {
            followed = player
        } else if current?.isPlaying != true {
            followed = MusicPlayer.allCases.first { tracks[$0]?.isPlaying == true }
                ?? (current == nil ? MusicPlayer.allCases.first { tracks[$0] != nil } : followed)
        }
    }
}
