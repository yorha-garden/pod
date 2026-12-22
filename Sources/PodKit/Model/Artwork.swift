import CoreGraphics
import Foundation
import ImageIO

/// A track's cover, already reduced to the size the island shows it at.
public struct Artwork: Equatable, @unchecked Sendable {
    /// Immutable, which is what makes it safe to hand between threads.
    public let image: CGImage
    /// The cover's own colour, light enough to read on black. What the time
    /// bar is tinted with.
    public let tint: Tint
    /// The cover's colour from left to right, one for each of the playing bars.
    public let columns: [Tint]

    public struct Tint: Equatable, Sendable {
        public var red: Double
        public var green: Double
        public var blue: Double
    }

    /// The longest side kept: the open island's artwork, at twice its size.
    static let maximumPixels = 112

    public init(image: CGImage) {
        let pixels = Self.pixels(of: image)
        self.image = image
        self.tint = Self.tint(of: pixels)
        self.columns = Self.columns(of: pixels)
    }

    private static let sampleSide = 18

    /// The cover in a few hundred pixels, four bytes to each.
    private static func pixels(of image: CGImage) -> [UInt8] {
        let side = sampleSide
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        return pixels
    }

    /// Averages down each strip of the cover, none so dark that a bar in it
    /// would be lost on black.
    private static func columns(of pixels: [UInt8]) -> [Tint] {
        let count = 6
        let width = sampleSide / count

        return (0..<count).map { column in
            var sum = (red: 0.0, green: 0.0, blue: 0.0)
            for y in 0..<sampleSide {
                for x in column * width..<(column + 1) * width {
                    let index = (y * sampleSide + x) * 4
                    sum.red += Double(pixels[index])
                    sum.green += Double(pixels[index + 1])
                    sum.blue += Double(pixels[index + 2])
                }
            }
            let area = Double(sampleSide * width * 255)
            let mean = Tint(red: sum.red / area, green: sum.green / area, blue: sum.blue / area)
            let peak = max(mean.red, mean.green, mean.blue)
            guard peak < darkest else { return mean }
            guard peak > 0.02 else { return Tint(red: darkest, green: darkest, blue: darkest) }
            let scale = darkest / peak
            return Tint(red: mean.red * scale, green: mean.green * scale, blue: mean.blue * scale)
        }
    }

    /// The strongest channel of the darkest bar.
    private static let darkest = 0.42

    /// The colour the cover is known by: of its hues, the one with the most
    /// colour in it, averaged and brought up to a set brightness. A plain
    /// average turns any cover with two colours in it to mud.
    private static func tint(of pixels: [UInt8]) -> Tint {
        let grey = Tint(red: brightness, green: brightness, blue: brightness)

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
