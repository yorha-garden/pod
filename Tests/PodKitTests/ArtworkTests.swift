import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import PodKit

@Suite("Artwork")
struct ArtworkTests {
    private func png(side: Int) throws -> Data {
        let context = try #require(CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let image = try #require(context.makeImage())
        let data = NSMutableData()
        let destination = try #require(
            CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        )
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    @Test("A cover is reduced to the size it is shown at")
    func reducesLargeCovers() throws {
        let artwork = try #require(Artwork(data: png(side: 1400)))
        #expect(artwork.image.width == Artwork.maximumPixels)
    }

    @Test("Data that is not an image gives no artwork")
    func rejectsOtherData() {
        #expect(Artwork(data: Data("not a picture".utf8)) == nil)
        #expect(Artwork(data: Data()) == nil)
    }

    @Test("The cover goes when the music does, and stays while the next one loads")
    @MainActor
    func artworkFollowsTheTrack() throws {
        let store = NowPlayingStore(initial: NowPlaying(title: "City Ruins", isPlaying: true))
        let cover = try #require(Artwork(data: png(side: 10)))
        store.updateArtwork(cover)

        store.update(NowPlaying(title: "Peaceful Sleep", isPlaying: true))
        #expect(store.artwork == cover)

        store.update(nil)
        #expect(store.artwork == nil)
    }

    @Test("Spotify's cover is only fetched over https")
    func coverAddress() {
        #expect(PlayerEvents.coverURL("https://i.scdn.co/image/ab") != nil)
        #expect(PlayerEvents.coverURL("http://i.scdn.co/image/ab") == nil)
        #expect(PlayerEvents.coverURL("file:///etc/hosts") == nil)
    }
}
