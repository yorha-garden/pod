import Foundation
import Testing
@testable import PodKit

@Suite("Music players")
struct MusicPlayerTests {
    private let playing = NowPlaying(title: "City Ruins", artist: "Emi Evans", isPlaying: true)
    private let paused = NowPlaying(title: "Peaceful Sleep", isPlaying: false)

    @Test("A player's notification becomes the track it names")
    func readsNotification() {
        let info: [AnyHashable: Any] = ["Player State": "Playing", "Name": "City Ruins", "Artist": "Emi Evans"]
        #expect(MusicPlayer.track(from: info) == playing)

        #expect(MusicPlayer.track(from: ["Player State": "Paused", "Name": "Peaceful Sleep"]) == paused)
    }

    @Test("A stopped player, or one with nothing to name, has no track")
    func stoppedIsNothing() {
        #expect(MusicPlayer.track(from: ["Player State": "Stopped", "Name": "City Ruins"]) == nil)
        #expect(MusicPlayer.track(from: ["Player State": "Playing", "Name": ""]) == nil)
        #expect(MusicPlayer.track(from: [:]) == nil)
    }

    @Test("The island follows whichever player started last")
    func followsLatest() {
        var board = PlayerBoard()
        board.report(playing, from: .music)
        board.report(playing, from: .spotify)
        #expect(board.followed == .spotify)
    }

    @Test("A paused player never takes the island from one that is playing")
    func pausedDoesNotTakeOver() {
        var board = PlayerBoard()
        board.report(playing, from: .spotify)
        board.report(paused, from: .music)
        #expect(board.followed == .spotify)
    }

    @Test("When the followed player pauses, one still playing takes over; otherwise the pause shows")
    func pauseFallsBack() {
        var board = PlayerBoard()
        board.report(playing, from: .music)
        board.report(playing, from: .spotify)
        board.report(paused, from: .spotify)
        #expect(board.followed == .music)

        board.report(paused, from: .music)
        #expect(board.followed == .music)
        #expect(board.current == paused)
    }

    @Test("A player that quits leaves the island to the other, or empty")
    func quitting() {
        var board = PlayerBoard()
        board.report(paused, from: .spotify)
        board.report(playing, from: .music)
        board.report(nil, from: .music)
        #expect(board.followed == .spotify)

        board.report(nil, from: .spotify)
        #expect(board.followed == nil)
        #expect(board.current == nil)
    }

    @Test("Only a new track playing is worth bringing the island out for")
    func worthShowing() {
        #expect(playing.isNews(after: nil))
        #expect(playing.isNews(after: paused))
        #expect(!paused.isNews(after: playing))

        var resumed = playing
        resumed.isPlaying = false
        #expect(!playing.isNews(after: resumed))
    }
}
