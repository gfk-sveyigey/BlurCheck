import Foundation
import CoreGraphics

extension AnalysisRaster {
    func makeImage() throws -> CGImage {
        guard let provider = CGDataProvider(data: Data(rgba) as CFData),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                  bytesPerRow: width * 4, space: space,
                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue).union(.byteOrder32Big),
                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else {
            throw DifferenceError.invalidRaster
        }
        return image
    }
}
