import Foundation
import Testing
@testable import PodKit

@MainActor
@Suite("Staying out for music")
struct IslandMusicTests {
    private let sink = RecordingSink()
    private let track = Announcement("Playing, City Ruins")

    private func makeController(preferences: AccessibilityPreferences = .standard) -> IslandController {
        IslandController(
            preferences: preferences,
            policy: DismissPolicy(base: 0.05, peek: 0.05, idle: 0.05),
            sink: sink
        )
    }

    @Test("The island stays out while music plays, and a little into a pause")
    func followsTheMusic() async throws {
        let controller = makeController()
        controller.setMusic(isPlaying: true)
        try await Task.sleep(for: .milliseconds(200))
        #expect(controller.state == .collapsed(.nowPlaying))

        controller.setMusic(isPlaying: false)
        #expect(controller.state == .collapsed(.nowPlaying))
        try await Task.sleep(for: .milliseconds(200))
        #expect(controller.state == .hidden)
    }

    @Test("Resuming within the pause keeps it out; the player quitting takes it away at once")
    func resumingAndQuitting() async throws {
        let controller = makeController()
        controller.setMusic(isPlaying: true)
        controller.setMusic(isPlaying: false)
        controller.setMusic(isPlaying: true)
        try await Task.sleep(for: .milliseconds(200))
        #expect(controller.state == .collapsed(.nowPlaying))

        controller.setMusic(isPlaying: nil)
        #expect(controller.state == .hidden)
    }

    @Test("Closing the open island goes back to the music")
    func closesToTheMusic() {
        let controller = makeController()
        controller.setMusic(isPlaying: true)
        controller.expandFromClick()
        controller.dismiss()
        #expect(controller.state == .collapsed(.nowPlaying))
    }

    @Test("Sent away, it stays away until the next track")
    func sentAway() {
        let controller = makeController()
        controller.setMusic(isPlaying: true)
        controller.dismiss()
        #expect(controller.state == .hidden)
        controller.setMusic(isPlaying: true)
        #expect(controller.state == .hidden)

        controller.showTrack(announcing: track)
        #expect(controller.state == .collapsed(.nowPlaying))
    }

    @Test("A new track is named for a moment, and said once")
    func namesTheTrack() async throws {
        let controller = makeController()
        controller.setMusic(isPlaying: true)
        controller.showTrack(announcing: track)
        #expect(controller.isPeeking)
        #expect(sink.posted == [track])

        try await Task.sleep(for: .milliseconds(200))
        #expect(!controller.isPeeking)
        #expect(controller.state == .collapsed(.nowPlaying))
    }

    @Test("Under the pointer a track's name stays until the pointer leaves")
    func pointerHoldsTheName() async throws {
        let controller = makeController()
        controller.setMusic(isPlaying: true)
        controller.setPointerInside(true)
        controller.showTrack(announcing: track)
        try await Task.sleep(for: .milliseconds(200))
        #expect(controller.isPeeking)

        controller.setPointerInside(false)
        #expect(!controller.isPeeking)
    }

    @Test("Under the pointer, paused music stays until the pointer leaves")
    func pointerHoldsThePause() async throws {
        let controller = makeController()
        controller.setMusic(isPlaying: true)
        controller.setPointerInside(true)
        controller.setMusic(isPlaying: false)
        try await Task.sleep(for: .milliseconds(200))
        #expect(controller.state == .collapsed(.nowPlaying))

        controller.setPointerInside(false)
        #expect(controller.state == .hidden)
    }

    @Test("An open island names a new track where it already does, without moving")
    func openIslandDoesNotPeek() {
        let controller = makeController()
        controller.setMusic(isPlaying: true)
        controller.expandFromClick()
        controller.showTrack(announcing: track)
        #expect(controller.state.isExpanded)
        #expect(!controller.isPeeking)
        #expect(sink.posted.last == track)
    }

    @Test("Closing the island puts its volume row away")
    func volumeRowCloses() {
        let controller = makeController()
        controller.expandFromClick()
        controller.showsVolume = true
        controller.dismiss()
        #expect(!controller.showsVolume)
    }
}

@Suite("Playback position")
struct PlaybackPositionTests {
    private let start = Date(timeIntervalSinceReferenceDate: 0)

    @Test("It moves on while playing, holds while paused, and stops at the end")
    func elapses() {
        let playing = PlaybackPosition(elapsed: 10, duration: 60, isPlaying: true, takenAt: start)
        #expect(playing.elapsed(at: start + 5) == 15)
        #expect(playing.elapsed(at: start + 500) == 60)
        #expect(playing.playing(false, at: start + 5).elapsed(at: start + 50) == 15)
    }

    @Test("Times read like a clock")
    func labels() {
        #expect(PlaybackPosition.label(0) == "0:00")
        #expect(PlaybackPosition.label(158.9) == "2:38")
        #expect(PlaybackPosition.label(3758) == "1:02:38")
        #expect(PlaybackPosition.label(-3) == "0:00")
    }

    @Test("A new track drops the last one's position; pausing keeps it")
    @MainActor
    func followsTheTrack() {
        let store = NowPlayingStore(initial: NowPlaying(title: "City Ruins", isPlaying: true))
        store.update(
            position: PlaybackPosition(elapsed: 10, duration: 60, isPlaying: true, takenAt: Date()),
            isShuffling: false
        )
        store.update(NowPlaying(title: "City Ruins", isPlaying: false))
        #expect(store.position?.isPlaying == false)

        store.update(NowPlaying(title: "Peaceful Sleep", isPlaying: true))
        #expect(store.position == nil)
    }
}
