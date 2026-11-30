import Foundation
import CoreGraphics

enum HeatmapRenderer {
    /// Fixed [0,1] scale: black -> red -> yellow -> white. Never auto-normalizes noise.
    static func render(_ map: DifferenceMap) throws -> CGImage {
        guard map.width > 0, map.height > 0, map.width <= Int.max / map.height / 4, map.values.count == map.width * map.height else { throw DifferenceError.invalidRaster }
        var bytes = [UInt8](repeating: 255, count: map.values.count * 4)
        for i in map.values.indices {
            if i % 4096 == 0 { try Task.checkCancellation() }
            let v = min(1, max(0, map.values[i].isFinite ? map.values[i] : 0))
            bytes[i * 4] = UInt8(min(1, v * 3) * 255)
            bytes[i * 4 + 1] = UInt8(min(1, max(0, v * 3 - 1)) * 255)
            bytes[i * 4 + 2] = UInt8(min(1, max(0, v * 3 - 2)) * 255)
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let image = CGImage(width: map.width, height: map.height, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: map.width * 4, space: space,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue).union(.byteOrder32Big),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { throw DifferenceError.invalidRaster }
        return image
    }
}
