// OnlySkyModels — `zoom` without a host region capture: a crop of a regular frame. The computer-use docs
// define zoom as the region "at full resolution … scaled to fit within your usual screenshot dimensions
// with its aspect ratio preserved"; a crop of the regular (downscaled) frame holds no more detail than the
// screenshot, so it is scaled up at most `maxUpscale` times — enough to give small text more of the image,
// not so much that it only costs tokens. A host that can capture the region at the display's resolution
// does so through `PlannerHost.captureZoom(region:)` instead.
import CoreGraphics
import Foundation
import ImageIO

enum PlannerZoom {
    /// Largest scale applied to the cropped region, relative to its size in screenshot pixels.
    static let maxUpscale = 2.0
    static let jpegQuality = 0.85

    /// The region of `jpeg` as a JPEG. `region` is in the pixels of the screenshot described by `geometry`;
    /// a frame of another size is cropped in proportion. The result fits within the screenshot's size,
    /// aspect ratio kept, scaled up at most `maxUpscale` times. nil when the data is not an image or the
    /// region is empty.
    static func crop(jpeg: Data, region: ComputerUseMapping.Region, geometry: ComputerUseMapping.Geometry) -> Data? {
        guard region.width > 0, region.height > 0, geometry.pixelWidth > 0, geometry.pixelHeight > 0,
              let source = CGImageSourceCreateWithData(jpeg as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }

        let scaleX = Double(image.width) / Double(geometry.pixelWidth)
        let scaleY = Double(image.height) / Double(geometry.pixelHeight)
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let wanted = CGRect(
            x: Double(region.x) * scaleX, y: Double(region.y) * scaleY,
            width: Double(region.width) * scaleX, height: Double(region.height) * scaleY
        ).integral.intersection(bounds)
        guard !wanted.isNull, wanted.width >= 1, wanted.height >= 1, let cropped = image.cropping(to: wanted) else { return nil }

        let fit = min(Double(geometry.pixelWidth) / Double(region.width), Double(geometry.pixelHeight) / Double(region.height))
        let scale = min(fit, maxUpscale)
        let width = max(1, Int((Double(region.width) * scale).rounded()))
        let height = max(1, Int((Double(region.height) * scale).rounded()))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
              ) else { return nil }
        context.interpolationQuality = .high
        context.draw(cropped, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let scaled = context.makeImage() else { return nil }

        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, scaled, [kCGImageDestinationLossyCompressionQuality: jpegQuality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}
