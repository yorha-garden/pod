import AppKit
import SwiftUI

/// Blurs whatever is on screen behind the open island, strongest beside the
/// island and fading to nothing at the view's left, right and bottom edges.
///
/// Public materials blur evenly and stop at a hard edge. This one uses the
/// window server's backdrop layer with a `variableBlur` filter, whose radius
/// follows a mask. Both are private QuartzCore classes, looked up by name in
/// this file and nowhere else; where either is missing the view draws nothing.
struct BackdropBlurView: NSViewRepresentable {
    /// The blur's radius where the mask is solid.
    let radius: CGFloat
    /// How far in from each soft edge the blur takes to reach full strength.
    let feather: CGFloat

    func makeNSView(context: Context) -> BlurringView {
        BlurringView(radius: radius, feather: feather)
    }

    func updateNSView(_ view: BlurringView, context: Context) {}

    final class BlurringView: NSView {
        private let radius: CGFloat
        private let feather: CGFloat
        private var maskedSize: CGSize = .zero

        init(radius: CGFloat, feather: CGFloat) {
            self.radius = radius
            self.feather = feather
            super.init(frame: .zero)
            wantsLayer = true
            setAccessibilityElement(false)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) is not supported")
        }

        override func makeBackingLayer() -> CALayer {
            guard let backdrop = NSClassFromString("CABackdropLayer") as? CALayer.Type else {
                return CALayer()
            }

            let layer = backdrop.init()
            // Sample the windows behind this one, not only this window's own
            // layers.
            layer.setValue(true, forKey: "windowServerAware")
            return layer
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()

            guard bounds.size != maskedSize, !bounds.isEmpty else { return }
            maskedSize = bounds.size
            layer?.filters = Self.filter(radius: radius, mask: mask(for: bounds.size)).map { [$0] }
        }

        private static func filter(radius: CGFloat, mask: CGImage?) -> NSObject? {
            let make = NSSelectorFromString("filterWithType:")
            guard
                let mask,
                let filters = NSClassFromString("CAFilter") as? NSObject.Type,
                filters.responds(to: make),
                let filter = filters.perform(make, with: "variableBlur")?.takeUnretainedValue() as? NSObject
            else {
                return nil
            }

            filter.setValue(radius, forKey: "inputRadius")
            filter.setValue(mask, forKey: "inputMaskImage")
            // Keeps the edges from darkening where the blur reaches past them.
            filter.setValue(true, forKey: "inputNormalizeEdges")
            return filter
        }

        /// Solid at the top centre, ramping to clear at the left, right and
        /// bottom edges. A point per pixel is plenty for a ramp this soft.
        private func mask(for size: CGSize) -> CGImage? {
            let width = Int(size.width.rounded(.up))
            let height = Int(size.height.rounded(.up))
            var pixels = [UInt8](repeating: 0, count: width * height * 4)

            for y in 0..<height {
                let fromBottom = Self.ramp(CGFloat(height - y) / feather)
                for x in 0..<width {
                    let fromSide = Self.ramp(CGFloat(min(x, width - x)) / feather)
                    pixels[(y * width + x) * 4 + 3] = UInt8(fromBottom * fromSide * 255)
                }
            }

            return CGDataProvider(data: Data(pixels) as CFData).flatMap { provider in
                CGImage(
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bitsPerPixel: 32,
                    bytesPerRow: width * 4,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                    provider: provider,
                    decode: nil,
                    shouldInterpolate: true,
                    intent: .defaultIntent
                )
            }
        }

        /// Slow off the edge: even a small radius is plainly blurred, so a
        /// straight ramp would show where it starts.
        private static func ramp(_ distance: CGFloat) -> CGFloat {
            let t = min(max(distance, 0), 1)
            return t * t * t
        }
    }
}
