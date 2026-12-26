import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Output size of a display capture: native pixels, scaled down so the long edge is ≤ `maxLongEdge`.
enum CaptureGeometry {
    static func outputSize(pointSize: CGSize, backingScale: Double, maxLongEdge: Int) -> (width: Int, height: Int) {
        let scale = backingScale > 0 ? backingScale : 1
        let nativeWidth = max(Double(pointSize.width) * scale, 1)
        let nativeHeight = max(Double(pointSize.height) * scale, 1)
        let limit = Double(max(maxLongEdge, 1))
        let factor = min(1, limit / max(nativeWidth, nativeHeight))
        let width = max(Int((nativeWidth * factor).rounded()), 1)
        let height = max(Int((nativeHeight * factor).rounded()), 1)
        return (width, height)
    }

    /// The part of `region` (global points) on `display` (its bounds, global points), whole points,
    /// relative to the display's origin — what `SCScreenshotConfiguration.sourceRect` takes. Nil when
    /// nothing of at least 1×1 point is left (off the display, empty, null or infinite).
    static func regionSource(_ region: CGRect, display: CGRect) -> CGRect? {
        guard !region.isNull, !region.isInfinite, !display.isNull, !display.isInfinite else { return nil }
        let clipped = region.standardized.intersection(display)
        guard !clipped.isNull, clipped.width >= 1, clipped.height >= 1 else { return nil }
        let whole = clipped.integral.intersection(display)
        return whole.offsetBy(dx: -display.minX, dy: -display.minY)
    }

    /// Screen points per image pixel (same on both axes: the aspect ratio is kept).
    static func pointsPerPixel(pointWidth: Double, pixelWidth: Int) -> Double {
        guard pixelWidth > 0 else { return 1 }
        return pointWidth / Double(pixelWidth)
    }
}

/// In-memory JPEG encoding (never touches the disk).
enum JPEGEncoder {
    static func encode(_ image: CGImage, quality: Double) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        let options = [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary
        CGImageDestinationAddImage(destination, image, options)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}

/// A small grayscale version of a frame, for "has the screen stopped changing?" comparisons.
struct LumaFrame: Equatable {
    static let defaultWidth = 64
    static let defaultHeight = 40
    /// Per-pixel luma difference ignored as JPEG noise or a blinking caret.
    static let defaultPixelTolerance = 10

    let width: Int
    let height: Int
    let pixels: [UInt8]
    /// Where the frame lies (`CapturedFrame.origin`): two displays may well look the same.
    let origin: CGPoint

    init(width: Int, height: Int, pixels: [UInt8], origin: CGPoint = .zero) {
        self.width = width
        self.height = height
        self.pixels = pixels
        self.origin = origin
    }

    /// Decodes `jpeg` and draws it into a `width`×`height` 8-bit grayscale grid.
    init?(jpeg: Data, width: Int = LumaFrame.defaultWidth, height: Int = LumaFrame.defaultHeight, origin: CGPoint = .zero) {
        guard width > 0, height > 0,
              let source = CGImageSourceCreateWithData(jpeg as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let context = CGContext(
                  data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
              ) else { return nil }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data else { return nil }
        let bytes = data.bindMemory(to: UInt8.self, capacity: width * height)
        self.init(width: width, height: height, pixels: Array(UnsafeBufferPointer(start: bytes, count: width * height)), origin: origin)
    }

    /// Fraction (0…1) of pixels whose luma differs by more than `pixelTolerance`; 1 if sizes or displays differ.
    func changedFraction(comparedTo other: LumaFrame, pixelTolerance: Int = LumaFrame.defaultPixelTolerance) -> Double {
        guard origin == other.origin, width == other.width, height == other.height, pixels.count == other.pixels.count, !pixels.isEmpty else {
            return 1
        }
        var changed = 0
        for index in pixels.indices where abs(Int(pixels[index]) - Int(other.pixels[index])) > pixelTolerance {
            changed += 1
        }
        return Double(changed) / Double(pixels.count)
    }
}
