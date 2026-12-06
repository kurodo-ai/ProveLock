import CoreGraphics
import Foundation
import ImageIO
import LockCore
import UniformTypeIdentifiers
import XCTest

final class JPEGDownscalerTests: XCTestCase {
    func testDownscaleCapsLongestEdge() throws {
        for (width, height, expectedHeight) in [(3_000, 2_000, 512), (4_032, 3_024, 576)] {
            let input = try JPEGFixture.make(width: width, height: height)
            let output = try JPEGDownscaler.downscale(input, maxEdge: 768, quality: 0.7)
            let source = try JPEGFixture.source(output)
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
            XCTAssertEqual(CGImageSourceGetType(source) as String?, UTType.jpeg.identifier)
            XCTAssertEqual(image.width, 768)
            XCTAssertEqual(image.height, expectedHeight)
        }
    }

    func testAppliesEXIFOrientationAndRemovesEXIFAndGPS() throws {
        let input = try JPEGFixture.make(width: 1_200, height: 800, metadata: [
            kCGImagePropertyOrientation: 6,
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: "fixture comment"],
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 35.0,
                kCGImagePropertyGPSLatitudeRef: "N",
                kCGImagePropertyGPSLongitude: 139.0,
                kCGImagePropertyGPSLongitudeRef: "E",
            ],
        ])
        let sourceProperties = try properties(of: input)
        XCTAssertEqual(sourceProperties[kCGImagePropertyOrientation] as? Int, 6)
        XCTAssertNotNil(sourceProperties[kCGImagePropertyExifDictionary])
        XCTAssertNotNil(sourceProperties[kCGImagePropertyGPSDictionary])

        let output = try JPEGDownscaler.downscale(input, maxEdge: 768, quality: 0.7)
        let image = try JPEGFixture.image(output)
        XCTAssertEqual(image.width, 512)
        XCTAssertEqual(image.height, 768)
        let outputProperties = try properties(of: output)
        XCTAssertEqual(outputProperties[kCGImagePropertyOrientation] as? Int ?? 1, 1)
        XCTAssertNil(outputProperties[kCGImagePropertyGPSDictionary])
        let exif = outputProperties[kCGImagePropertyExifDictionary] as? [CFString: Any]
        XCTAssertNil(exif?[kCGImagePropertyExifUserComment])
    }

    func testSmallJPEGIsNotEnlarged() throws {
        let input = try JPEGFixture.make(width: 160, height: 120)
        let output = try JPEGDownscaler.downscale(input, maxEdge: 768, quality: 0.7)
        let image = try JPEGFixture.image(output)
        XCTAssertEqual(image.width, 160)
        XCTAssertEqual(image.height, 120)
    }

    func testInvalidJPEGAndNonpositiveCapThrow() throws {
        XCTAssertThrowsError(try JPEGDownscaler.downscale(Data("invalid image".utf8), maxEdge: 768, quality: 0.7))
        let jpeg = try JPEGFixture.make(width: 64, height: 64)
        XCTAssertThrowsError(try JPEGDownscaler.downscale(jpeg, maxEdge: 0, quality: 0.7))
    }

    private func properties(of data: Data) throws -> [CFString: Any] {
        let source = try JPEGFixture.source(data)
        return try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
    }
}

enum JPEGFixture {
    static func make(width: Int, height: Int, metadata: [CFString: Any] = [:]) throws -> Data {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try XCTUnwrap(context.makeImage())
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(
            data, UTType.jpeg.identifier as CFString, 1, nil
        ))
        CGImageDestinationAddImage(destination, image, metadata as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw FixtureError.encodingFailed }
        return data as Data
    }

    static func source(_ data: Data) throws -> CGImageSource {
        try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
    }

    static func image(_ data: Data) throws -> CGImage {
        try XCTUnwrap(CGImageSourceCreateImageAtIndex(source(data), 0, nil))
    }

    private enum FixtureError: Error { case encodingFailed }
}
