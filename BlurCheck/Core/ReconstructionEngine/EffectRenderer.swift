import Foundation
import CoreImage
import CoreGraphics

/// Rendering depends only on source, parameters and geometry; never Actual Processed.
enum EffectRenderer {
    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    private static let context = CIContext(options: [.workingColorSpace: space, .cacheIntermediates: false])

    static func render(source: CGImage, bounds: CGRect, parameters: EffectParameters) throws -> AnalysisRaster {
        guard parameters.isValid else { throw ReconstructionError.invalidParameters }
        let frame = CGRect(x: 0, y: 0, width: source.width, height: source.height)
        guard frame.contains(bounds), bounds.width > 0, bounds.height > 0 else { throw ReconstructionError.invalidRegion }
        let rect = bounds.integral.intersection(frame)
        switch parameters {
        case let .gradientBlur(value):
            return try GradientBlurSimulator.render(source: source, bounds: rect, parameters: value)
        case let .gaussian(radius):
            let ciRect = CGRect(x: rect.minX, y: CGFloat(source.height) - rect.maxY, width: rect.width, height: rect.height)
            let blurred = CIImage(cgImage: source).clampedToExtent()
                .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: radius])
            guard let image = context.createCGImage(blurred, from: ciRect, format: .RGBA8, colorSpace: space) else {
                throw DifferenceError.invalidRaster
            }
            return try AnalysisRaster(image: image)
        case let .pixelation(blockSize, x, y):
            return try PixelationSimulator.render(source: source, bounds: rect, blockSize: blockSize, offsetX: x, offsetY: y)
        case let .gradient(parameters):
            guard let crop = source.cropping(to: rect) else { throw DifferenceError.invalidRaster }
            let raster = try AnalysisRaster(image: crop)
            var bytes = raster.rgba
            let coordinate = parameters.geometry.prepared(width: raster.width, height: raster.height)
            for y in 0..<raster.height {
                if y % 16 == 0 { try Task.checkCancellation() }
                for x in 0..<raster.width {
                    let t = coordinate.value(x: (Float(x) + 0.5) / Float(raster.width), y: (Float(y) + 0.5) / Float(raster.height))
                    let i = (y * raster.width + x) * 4
                    for c in 0..<3 {
                        bytes[i + c] = UInt8((parameters.composite(source: Float(raster.rgba[i + c]) / 255, channel: c, position: t) * 255).rounded())
                    }
                    bytes[i + 3] = 255
                }
            }
            return try AnalysisRaster(width: raster.width, height: raster.height, rgba: bytes)
        case let .solid(color): return try mask(source: source, rect: rect, color: color, alpha: 1)
        case let .alpha(color, alpha): return try mask(source: source, rect: rect, color: color, alpha: alpha)
        }
    }

    private static func mask(source: CGImage, rect: CGRect, color: EffectColor, alpha: Float) throws -> AnalysisRaster {
        guard let crop = source.cropping(to: rect) else { throw DifferenceError.invalidRaster }
        let raster = try AnalysisRaster(image: crop)
        var bytes = raster.rgba
        let channels = color.components
        for y in 0..<raster.height {
            if y % 32 == 0 { try Task.checkCancellation() }
            for x in 0..<raster.width {
                let i = (y * raster.width + x) * 4
                for c in 0..<3 {
                    bytes[i + c] = UInt8(min(255, max(0, ((1 - alpha) * Float(bytes[i + c]) + alpha * channels[c] * 255).rounded())))
                }
                bytes[i + 3] = 255
            }
        }
        return try AnalysisRaster(width: raster.width, height: raster.height, rgba: bytes)
    }
}
