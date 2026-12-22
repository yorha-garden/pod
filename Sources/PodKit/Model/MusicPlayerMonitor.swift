import AppKit

/// Follows the music players that are running, and passes commands on to them.
///
/// Changes arrive as the players' own notifications and need no permission.
/// Reading what is already on when Pod starts, and controlling a player, are
/// Apple events: macOS asks the user once per player.
@MainActor
public final class MusicPlayerMonitor: NSObject {
    private var board = PlayerBoard()
    private let onChange: (NowPlaying?) -> Void
    private let onArtwork: (Artwork?) -> Void
    private let onDetails: (PlayerDetails) -> Void
    /// The track whose cover was last asked for.
    private var artworkSubject: ArtworkSubject?
    /// Apple events wait for an answer, and the first waits for the user to
    /// answer the permission prompt, so they never run on the main thread.
    private let events = DispatchQueue(label: "dev.yorha.pod.players", qos: .userInitiated)

    public init(
        onChange: @escaping (NowPlaying?) -> Void,
        onArtwork: @escaping (Artwork?) -> Void,
        onDetails: @escaping (PlayerDetails) -> Void
    ) {
        self.onChange = onChange
        self.onArtwork = onArtwork
        self.onDetails = onDetails
        super.init()
    }

    /// The player the island follows, while it is playing.
    public var playing: MusicPlayer? {
        board.current?.isPlaying == true ? board.followed : nil
    }

    public func start() {
        for player in MusicPlayer.allCases {
            // Immediately, or AppKit holds notifications back while Pod is not
            // the active app — which it never is.
            DistributedNotificationCenter.default().addObserver(
                self,
                selector: #selector(playerDidChange),
                name: player.changeNotification,
                object: nil,
                suspensionBehavior: .deliverImmediately
            )
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(applicationDidTerminate),
            name: NSWorkspace.didTerminateApplicationNotification,
            object: nil
        )

        for player in MusicPlayer.allCases where player.isRunning {
            events.async { [weak self] in
                guard let track = PlayerEvents.currentTrack(of: player) else { return }
                DispatchQueue.main.async { self?.report(track, from: player) }
            }
        }
    }

    public func send(_ command: MediaCommand) {
        guard let player = board.followed, player.isRunning else { return }

        events.async { [weak self] in
            do {
                try PlayerEvents.send(command, to: player)
                DispatchQueue.main.async { self?.refreshDetails() }
            } catch {
                NSLog("Pod could not control %@: %@", player.bundleIdentifier, error.localizedDescription)
                // The island already shows the command as done; put it right.
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.onChange(self.board.current)
                }
            }
        }
    }

    @objc private func playerDidChange(_ notification: Notification) {
        guard let player = MusicPlayer.allCases.first(where: { $0.changeNotification == notification.name }) else {
            return
        }
        report(MusicPlayer.track(from: notification.userInfo ?? [:]), from: player)
    }

    @objc private func applicationDidTerminate(_ notification: Notification) {
        let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        guard let player = MusicPlayer.allCases.first(where: { $0.bundleIdentifier == app?.bundleIdentifier }) else {
            return
        }
        report(nil, from: player)
    }

    private func report(_ track: NowPlaying?, from player: MusicPlayer) {
        board.report(track, from: player)
        onChange(board.current)
        loadArtwork()
        refreshDetails()
    }

    /// Asks the player where in the track it is and whether it shuffles. It
    /// announces neither, so this is asked whenever something has changed and
    /// when the island opens.
    public func refreshDetails() {
        guard let player = board.followed, player.isRunning else { return }

        events.async { [weak self] in
            guard let details = PlayerEvents.details(of: player) else { return }
            DispatchQueue.main.async {
                guard let self, self.board.followed == player else { return }
                self.onDetails(details)
            }
        }
    }

    /// Asks for the cover of a new track. An answer that arrives after the track
    /// has changed again is dropped.
    private func loadArtwork() {
        let subject = board.followed.flatMap { player in
            board.current.map { ArtworkSubject(player: player, title: $0.title, artist: $0.artist) }
        }
        guard subject != artworkSubject else { return }
        artworkSubject = subject

        if let subject {
            loadArtwork(for: subject, retryingAfter: Self.artworkRetries[...])
        }
    }

    /// When to ask again for a cover that was not to be had. A streamed track's
    /// arrives a little after the track does, and while macOS waits for the user
    /// to allow the question, asking runs out of time.
    private static let artworkRetries: [TimeInterval] = [1, 2, 4, 8, 16]

    private func loadArtwork(for subject: ArtworkSubject, retryingAfter delays: ArraySlice<TimeInterval>) {
        guard subject.player.isRunning else { return }

        events.async { [weak self] in
            let artwork = PlayerEvents.artwork(from: subject.player)
            DispatchQueue.main.async {
                guard let self, self.artworkSubject == subject else { return }
                self.onArtwork(artwork)

                guard artwork == nil, let delay = delays.first else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    guard let self, self.artworkSubject == subject else { return }
                    self.loadArtwork(for: subject, retryingAfter: delays.dropFirst())
                }
            }
        }
    }

    private struct ArtworkSubject: Equatable {
        var player: MusicPlayer
        var title: String
        var artist: String?
    }
}

extension MusicPlayer {
    /// Checked before every Apple event, because sending one to a player that
    /// is not running would launch it.
    var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).isEmpty
    }
}

/// What a player only says when asked.
public struct PlayerDetails: Equatable, Sendable {
    public var position: PlaybackPosition?
    public var isShuffling: Bool?
}

/// The few Apple events Pod sends, by the codes in the players' scripting
/// dictionaries. The two share all of them but the commands' event class.
enum PlayerEvents {
    static func send(_ command: MediaCommand, to player: MusicPlayer) throws {
        let suite = player == .music ? "hook" : "spfy"

        switch command {
        case .play: _ = try event(suite, "Play", to: player)
        case .pause: _ = try event(suite, "Paus", to: player)
        case .next: _ = try event(suite, "Next", to: player)
        case .previous: _ = try event(suite, "Prev", to: player)
        case .toggleShuffle:
            let shuffle = property(shuffleCode(of: player), of: .null())
            let isOn = try get(shuffle, from: player)?.booleanValue ?? false
            try set(shuffle, to: NSAppleEventDescriptor(boolean: !isOn), in: player)
        case let .seek(time):
            try set(property("pPos", of: .null()), to: NSAppleEventDescriptor(double: time), in: player)
        }
    }

    static func details(of player: MusicPlayer) -> PlayerDetails? {
        guard let state = try? get(property("pPlS", of: .null()), from: player)?.enumCodeValue else { return nil }

        let elapsed = try? get(property("pPos", of: .null()), from: player)?.doubleValue
        let length = try? get(property("pDur", of: property("pTrk", of: .null())), from: player)?.doubleValue
        let position = elapsed.flatMap { elapsed in
            length.map { length in
                PlaybackPosition(
                    elapsed: elapsed,
                    // Spotify counts a track's length in milliseconds.
                    duration: player == .spotify ? length / 1000 : length,
                    isPlaying: state == code("kPSP"),
                    takenAt: Date()
                )
            }
        }
        return PlayerDetails(
            position: position,
            isShuffling: try? get(property(shuffleCode(of: player), of: .null()), from: player)?.booleanValue
        )
    }

    private static func shuffleCode(of player: MusicPlayer) -> String {
        player == .music ? "pShE" : "pShu"
    }

    static func currentTrack(of player: MusicPlayer) -> NowPlaying? {
        let track = property("pTrk", of: .null())

        guard
            let state = try? get(property("pPlS", of: .null()), from: player)?.enumCodeValue,
            state != code("kPSS"),
            let title = try? get(property("pnam", of: track), from: player)?.stringValue, !title.isEmpty
        else {
            return nil
        }
        let artist = try? get(property("pArt", of: track), from: player)?.stringValue
        return NowPlaying(title: title, artist: artist, isPlaying: state == code("kPSP"))
    }

    /// Music hands over the picture itself; Spotify, an address to fetch it
    /// from.
    static func artwork(from player: MusicPlayer) -> Artwork? {
        let track = property("pTrk", of: .null())

        switch player {
        case .music:
            let picture = property("pRaw", of: element("cArt", 1, of: track))
            return (try? get(picture, from: player)?.data).flatMap(Artwork.init(data:))
        case .spotify:
            guard
                let address = try? get(property("aUrl", of: track), from: player)?.stringValue,
                let url = coverURL(address)
            else {
                return nil
            }
            // Already off the main thread, on a queue that does one thing at
            // a time.
            return (try? Data(contentsOf: url)).flatMap(Artwork.init(data:))
        }
    }

    static func coverURL(_ address: String) -> URL? {
        URL(string: address).flatMap { $0.scheme == "https" ? $0 : nil }
    }

    private static func get(
        _ object: NSAppleEventDescriptor,
        from player: MusicPlayer
    ) throws -> NSAppleEventDescriptor? {
        try event("core", "getd", to: player, object: object).paramDescriptor(forKeyword: keyDirectObject)
    }

    private static func set(
        _ object: NSAppleEventDescriptor,
        to value: NSAppleEventDescriptor,
        in player: MusicPlayer
    ) throws {
        _ = try event("core", "setd", to: player, object: object, data: value)
    }

    private static func event(
        _ eventClass: String,
        _ id: String,
        to player: MusicPlayer,
        object: NSAppleEventDescriptor? = nil,
        data: NSAppleEventDescriptor? = nil
    ) throws -> NSAppleEventDescriptor {
        let event = NSAppleEventDescriptor(
            eventClass: code(eventClass),
            eventID: code(id),
            targetDescriptor: NSAppleEventDescriptor(bundleIdentifier: player.bundleIdentifier),
            returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID)
        )
        if let object {
            event.setParam(object, forKeyword: keyDirectObject)
        }
        if let data {
            event.setParam(data, forKeyword: code("data"))
        }
        return try event.sendEvent(options: .waitForReply, timeout: 10)
    }

    /// `property of container`, as an object specifier.
    private static func property(_ name: String, of container: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        specifier("prop", by: "prop", NSAppleEventDescriptor(typeCode: code(name)), of: container)
    }

    /// `element index of container`, counting from 1.
    private static func element(
        _ name: String,
        _ index: Int32,
        of container: NSAppleEventDescriptor
    ) -> NSAppleEventDescriptor {
        specifier(name, by: "indx", NSAppleEventDescriptor(int32: index), of: container)
    }

    private static func specifier(
        _ want: String,
        by form: String,
        _ selection: NSAppleEventDescriptor,
        of container: NSAppleEventDescriptor
    ) -> NSAppleEventDescriptor {
        let record = NSAppleEventDescriptor.record()
        record.setDescriptor(NSAppleEventDescriptor(typeCode: code(want)), forKeyword: code("want"))
        record.setDescriptor(NSAppleEventDescriptor(enumCode: code(form)), forKeyword: code("form"))
        record.setDescriptor(selection, forKeyword: code("seld"))
        record.setDescriptor(container, forKeyword: code("from"))
        return record.coerce(toDescriptorType: code("obj ")) ?? record
    }

    private static func code(_ text: String) -> FourCharCode {
        text.utf8.reduce(0) { $0 << 8 | FourCharCode($1) }
    }
}
