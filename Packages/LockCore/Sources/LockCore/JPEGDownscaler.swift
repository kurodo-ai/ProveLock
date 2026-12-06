import Foundation
import ImageIO

/// Shrinks a JPEG so its longest edge is at most `maxEdge` pixels before it is
/// sent to the AI. EXIF orientation is applied to the pixels, and no metadata
/// (EXIF/GPS) is copied to the output. Smaller images are re-encoded, not upscaled.
public enum JPEGDownscaler {
    enum Failure: Error, Equatable {
        case unreadableImage
        case encodingFailed
    }

    public static func downscale(_ data: Data, maxEdge: Int, quality: Double) throws -> Data {
        guard maxEdge > 0,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0 else {
            throw Failure.unreadableImage
        }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxEdge,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw Failure.unreadableImage
        }

        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, "public.jpeg" as CFString, 1, nil) else {
            throw Failure.encodingFailed
        }
        let encodeOptions: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: min(max(quality, 0), 1),
        ]
        CGImageDestinationAddImage(destination, image, encodeOptions as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw Failure.encodingFailed
        }
        return output as Data
    }
}
