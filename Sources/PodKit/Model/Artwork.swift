import CoreGraphics
import Foundation
import ImageIO

/// A track's cover, already reduced to the size the island shows it at.
public struct Artwork: Equatable, @unchecked Sendable {
    /// Immutable, which is what makes it safe to hand between threads.
    public let image: CGImage

    /// The longest side kept: the open island's artwork, at twice its size.
    static let maximumPixels = 112

    public init(image: CGImage) {
        self.image = image
    }

    /// Players hand out covers in the thousands of pixels, so the full image
    /// is never decoded. Nil when the data is not an image.
    public init?(data: Data) {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Self.maximumPixels,
        ]
        guard
            let source = CGImageSourceCreateWithData(data as CFData, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else {
            return nil
        }
        self.image = image
    }

    public static func == (lhs: Artwork, rhs: Artwork) -> Bool {
        lhs.image === rhs.image
    }
}
