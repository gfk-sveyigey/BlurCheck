import XCTest
import UIKit
import ImageIO
import UniformTypeIdentifiers
@testable import BlurCheck

final class ImageImportTests: XCTestCase {
    func testRequiresBothImages() {
        XCTAssertEqual(ImagePairValidator.validate(original: nil, processed: nil), .missingImages)
        XCTAssertEqual(ImagePairValidator.validate(original: PixelSize(width: 4, height: 3), processed: nil), .missingImages)
    }

    func testStrictDimensions() {
        let size = PixelSize(width: 4, height: 3)
        XCTAssertEqual(ImagePairValidator.validate(original: size, processed: size), .valid)
        for other in [PixelSize(width: 3, height: 4), PixelSize(width: 5, height: 3), PixelSize(width: 4, height: 4)] {
            XCTAssertEqual(ImagePairValidator.validate(original: size, processed: other), .sizeMismatch(original: size, processed: other))
        }
    }

    func testRejectsInvalidData() {
        XCTAssertThrowsError(try ImageDecoder.decode(Data("invalid".utf8)))
    }

    func testAllEXIFOrientationsAndOriginalPreservation() throws {
        for orientation in 1...8 {
            let data = try fixture(orientation: orientation)
            let image = try ImageDecoder.decode(data)
            XCTAssertEqual(image.originalData, data)
            XCTAssertEqual(image.encodedSize, PixelSize(width: 4, height: 2))
            XCTAssertEqual(image.pixelSize, orientation >= 5 ? PixelSize(width: 2, height: 4) : PixelSize(width: 4, height: 2))
            XCTAssertEqual(image.exifOrientation, UInt32(orientation))
        }
    }

    func testAlphaAndSRGBNormalization() throws {
        let image = try ImageDecoder.decode(fixture(orientation: 1))
        XCTAssertTrue(image.hasAlpha)
        XCTAssertEqual(image.normalizedImage.colorSpace?.name, CGColorSpace.sRGB)
        let bytes = try XCTUnwrap(image.normalizedImage.dataProvider?.data)
        let pointer = try XCTUnwrap(CFDataGetBytePtr(bytes))
        XCTAssertEqual(Double(pointer[3]), 128, accuracy: 1)
    }

    func testOrientationCorrectsPixelPlacement() throws {
        let first = try ImageDecoder.decode(fixture(orientation: 1))
        let flipped = try ImageDecoder.decode(fixture(orientation: 3))
        let a = try XCTUnwrap(first.normalizedImage.dataProvider?.data)
        let b = try XCTUnwrap(flipped.normalizedImage.dataProvider?.data)
        let pa = try XCTUnwrap(CFDataGetBytePtr(a))
        let pb = try XCTUnwrap(CFDataGetBytePtr(b))
        let last = flipped.normalizedImage.bytesPerRow + 3 * 4
        for channel in 0..<4 { XCTAssertEqual(pa[channel], pb[last + channel]) }
    }

    private func fixture(orientation: Int) throws -> Data {
        let colorSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.displayP3))
        let context = try XCTUnwrap(CGContext(data: nil, width: 4, height: 2, bitsPerComponent: 8, bytesPerRow: 16,
                                             space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(colorSpace: colorSpace, components: [1, 0, 0, 0.5])!)
        context.fill(CGRect(x: 0, y: 0, width: 4, height: 2))
        context.setFillColor(CGColor(colorSpace: colorSpace, components: [0, 0, 1, 1])!)
        context.fill(CGRect(x: 3, y: 1, width: 1, height: 1))
        let image = try XCTUnwrap(context.makeImage())
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, UTType.tiff.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, [kCGImagePropertyOrientation: orientation] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return data as Data
    }
}
