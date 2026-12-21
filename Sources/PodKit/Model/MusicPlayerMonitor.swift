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
    /// Apple events wait for an answer, and the first waits for the user to
    /// answer the permission prompt, so they never run on the main thread.
    private let events = DispatchQueue(label: "dev.yorha.pod.players", qos: .userInitiated)

    public init(onChange: @escaping (NowPlaying?) -> Void) {
        self.onChange = onChange
        super.init()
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
    }
}

extension MusicPlayer {
    /// Checked before every Apple event, because sending one to a player that
    /// is not running would launch it.
    var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).isEmpty
    }
}

/// The few Apple events Pod sends, by the codes in the players' scripting
/// dictionaries. The two share all of them but the commands' event class.
enum PlayerEvents {
    static func send(_ command: MediaCommand, to player: MusicPlayer) throws {
        let id = switch command {
        case .play: "Play"
        case .pause: "Paus"
        case .next: "Next"
        case .previous: "Prev"
        }
        _ = try event(player == .music ? "hook" : "spfy", id, to: player)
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

    private static func get(
        _ object: NSAppleEventDescriptor,
        from player: MusicPlayer
    ) throws -> NSAppleEventDescriptor? {
        try event("core", "getd", to: player, object: object).paramDescriptor(forKeyword: keyDirectObject)
    }

    private static func event(
        _ eventClass: String,
        _ id: String,
        to player: MusicPlayer,
        object: NSAppleEventDescriptor? = nil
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
        return try event.sendEvent(options: .waitForReply, timeout: 10)
    }

    /// `property of container`, as an object specifier.
    private static func property(_ name: String, of container: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        let record = NSAppleEventDescriptor.record()
        record.setDescriptor(NSAppleEventDescriptor(typeCode: code("prop")), forKeyword: code("want"))
        record.setDescriptor(NSAppleEventDescriptor(enumCode: code("prop")), forKeyword: code("form"))
        record.setDescriptor(NSAppleEventDescriptor(typeCode: code(name)), forKeyword: code("seld"))
        record.setDescriptor(container, forKeyword: code("from"))
        return record.coerce(toDescriptorType: code("obj ")) ?? record
    }

    private static func code(_ text: String) -> FourCharCode {
        text.utf8.reduce(0) { $0 << 8 | FourCharCode($1) }
    }
}
