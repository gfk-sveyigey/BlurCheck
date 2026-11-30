import XCTest
import CoreGraphics
import CoreImage
import ImageIO
import UniformTypeIdentifiers
@testable import BlurCheck

/// Independent fixture generation. Does not call EffectSimulator or the detectors.
enum EffectGroundTruth {
    static func image(width: Int = 96, height: Int = 80,
                      pixel: (Int, Int) -> [UInt8]) throws -> CGImage {
        var bytes = [UInt8]()
        for y in 0..<height { for x in 0..<width { bytes.append(contentsOf: pixel(x, y)) } }
        let provider = try XCTUnwrap(CGDataProvider(data: Data(bytes) as CFData))
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        return try XCTUnwrap(CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: width * 4, space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue).union(.byteOrder32Big),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
    }

    static func texture(width: Int = 96, height: Int = 80) throws -> CGImage {
        try image(width: width, height: height) { x, y in
            let noise = (x * 73 + y * 151 + (x * y * 19) % 251) % 101
            let checker = ((x / 11 + y / 9) % 2) * 75
            let r = 25 + noise + checker
            let g = 30 + (noise * 3 % 100) + ((x / 17) % 2) * 70
            let b = 35 + (noise * 7 % 95) + ((y / 13) % 2) * 65
            return [UInt8(r), UInt8(g), UInt8(b), 255]
        }
    }

    static func gaussian(_ source: CGImage, radius: Float) throws -> CGImage {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = CIContext(options: [.workingColorSpace: space, .cacheIntermediates: false])
        let filter = try XCTUnwrap(CIFilter(name: "CIGaussianBlur"))
        filter.setValue(CIImage(cgImage: source).clampedToExtent(), forKey: kCIInputImageKey)
        filter.setValue(radius, forKey: kCIInputRadiusKey)
        return try XCTUnwrap(context.createCGImage(try XCTUnwrap(filter.outputImage),
            from: CGRect(x: 0, y: 0, width: source.width, height: source.height), format: .RGBA8, colorSpace: space))
    }

    static func overlay(_ source: CGImage, color: [Float], alpha: Float,
                        region: CGRect? = nil) throws -> CGImage {
        let raw = try AnalysisRaster(image: source)
        return try image(width: source.width, height: source.height) { x, y in
            let i = (y * source.width + x) * 4
            if let region, !region.contains(CGPoint(x: x, y: y)) { return Array(raw.rgba[i..<(i + 4)]) }
            return (0..<3).map { c in
                UInt8(min(255, max(0, ((1 - alpha) * Float(raw.rgba[i + c]) + alpha * color[c] * 255).rounded())))
            } + [255]
        }
    }

    static func jpeg(_ source: CGImage, quality: Float = 0.90) throws -> CGImage {
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, source, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return try ImageDecoder.decode(data as Data).normalizedImage
    }

    static func replacing(_ source: CGImage, with replacement: CGImage, in rect: CGRect) throws -> CGImage {
        let a = try AnalysisRaster(image: source), b = try AnalysisRaster(image: replacement)
        return try image(width: source.width, height: source.height) { x, y in
            let i = (y * source.width + x) * 4
            return Array((rect.contains(CGPoint(x: x, y: y)) ? b.rgba : a.rgba)[i..<(i + 4)])
        }
    }
}
