import CoreGraphics
import Foundation
import ImageIO

/// A track's cover, already reduced to the size the island shows it at.
public struct Artwork: Equatable, @unchecked Sendable {
    /// Immutable, which is what makes it safe to hand between threads.
    public let image: CGImage
    /// The cover's own colour, light enough to read on black. What the time
    /// bar and the playing bars are tinted with.
    public let tint: Tint

    public struct Tint: Equatable, Sendable {
        public var red: Double
        public var green: Double
        public var blue: Double
    }

    /// The longest side kept: the open island's artwork, at twice its size.
    static let maximumPixels = 112

    public init(image: CGImage) {
        self.image = image
        self.tint = Self.tint(of: image)
    }

    /// The colour the cover is known by: of its hues, the one with the most
    /// colour in it, averaged and brought up to a set brightness. A plain
    /// average turns any cover with two colours in it to mud.
    static func tint(of image: CGImage) -> Tint {
        let side = 16
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let grey = Tint(red: brightness, green: brightness, blue: brightness)

        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return grey }

        // Six hues: warm next to warm, cool next to cool.
        var hues = [(red: Double, green: Double, blue: Double, weight: Double)](repeating: (0, 0, 0, 0), count: 6)
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let (red, green, blue) = (Double(pixels[index]), Double(pixels[index + 1]), Double(pixels[index + 2]))
            let peak = max(red, green, blue)
            let chroma = peak - min(red, green, blue)
            guard chroma > 0 else { continue }

            let hue = switch peak {
            case red: (green - blue) / chroma
            case green: 2 + (blue - red) / chroma
            default: 4 + (red - green) / chroma
            }
            // Vividness counts for more than area.
            let weight = chroma * chroma / peak
            let bucket = Int(hue + 6) % 6
            hues[bucket].red += red * weight
            hues[bucket].green += green * weight
            hues[bucket].blue += blue * weight
            hues[bucket].weight += weight
        }

        guard let main = hues.max(by: { $0.weight < $1.weight }) else { return grey }
        let peak = max(main.red, main.green, main.blue)
        let chroma = peak - min(main.red, main.green, main.blue)
        // Black and white covers have a trace of some hue; leave them grey.
        guard peak > 0, chroma / peak > 0.08 else { return grey }

        let scale = brightness / peak
        return Tint(red: main.red * scale, green: main.green * scale, blue: main.blue * scale)
    }

    /// How bright a tint's strongest channel is.
    private static let brightness = 0.6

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
        self.init(image: image)
    }

    public static func == (lhs: Artwork, rhs: Artwork) -> Bool {
        lhs.image === rhs.image
    }
}
