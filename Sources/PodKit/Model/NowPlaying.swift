import Foundation

/// What is playing, as far as Pod knows.
public struct NowPlaying: Equatable, Sendable {
    public var title: String
    public var artist: String?
    public var isPlaying: Bool

    public init(title: String, artist: String? = nil, isPlaying: Bool = false) {
        self.title = title
        self.artist = artist
        self.isPlaying = isPlaying
    }

    /// What a screen reader should hear for the track's cover.
    public var artworkDescription: String {
        guard let artist, !artist.isEmpty else { return "Artwork for \(title)" }
        return "Artwork for \(title) by \(artist)"
    }

    /// Whether this is a different track starting, rather than the same one
    /// pausing or going on.
    public func isNews(after previous: NowPlaying?) -> Bool {
        isPlaying && (title != previous?.title || artist != previous?.artist)
    }

    /// What a screen reader should hear for this snapshot.
    ///
    /// Built on the model rather than in the view, so the sentence a VoiceOver
    /// user gets is covered by tests instead of being whatever the layout
    /// happened to concatenate.
    public var accessibilityDescription: String {
        let state = isPlaying ? "Playing" : "Paused"

        if let artist, !artist.isEmpty {
            return "\(state), \(title), by \(artist)"
        }

        return "\(state), \(title)"
    }
}

public enum MediaCommand: Equatable, Sendable {
    case play
    case pause
    case next
    case previous
    case toggleShuffle
    /// Move to this many seconds into the track.
    case seek(TimeInterval)
}

/// Holds the current media snapshot for the view layer.
///
/// The backend is a closure seam: `MusicPlayerMonitor` fills it in the app,
/// and tests leave it empty.
@MainActor
public final class NowPlayingStore: ObservableObject {
    @Published public private(set) var snapshot: NowPlaying?

    /// The track's cover. It arrives after the track does; until then the last
    /// one stays, so the change is a single turn from cover to cover.
    @Published public private(set) var artwork: Artwork?

    /// How far in the track is, or nil while the player has not said.
    @Published public private(set) var position: PlaybackPosition?

    /// Whether the player shuffles, or nil while it has not said.
    @Published public private(set) var isShuffling: Bool?

    private let perform: (MediaCommand) -> Void

    public init(initial: NowPlaying? = nil, perform: @escaping (MediaCommand) -> Void = { _ in }) {
        self.snapshot = initial
        self.perform = perform
    }

    public func update(_ snapshot: NowPlaying?) {
        let isSameTrack = snapshot?.title == self.snapshot?.title && snapshot?.artist == self.snapshot?.artist
        self.snapshot = snapshot

        if snapshot == nil {
            artwork = nil
        }
        // The last track's position says nothing about this one.
        position = isSameTrack ? position?.playing(snapshot?.isPlaying ?? false, at: Date()) : nil
    }

    public func update(position: PlaybackPosition?, isShuffling: Bool?) {
        self.position = position
        self.isShuffling = isShuffling
    }

    public func updateArtwork(_ artwork: Artwork?) {
        self.artwork = artwork
    }

    /// Applies a command locally, so the button answers at once, then forwards
    /// it. The player's own report follows and has the last word.
    public func send(_ command: MediaCommand) {
        switch command {
        case .play:
            snapshot?.isPlaying = true
            position = position?.playing(true, at: Date())
        case .pause:
            snapshot?.isPlaying = false
            position = position?.playing(false, at: Date())
        case .next, .previous:
            break
        case .toggleShuffle:
            isShuffling?.toggle()
        case let .seek(time):
            position?.elapsed = time
            position?.takenAt = Date()
        }

        perform(command)
    }
}
