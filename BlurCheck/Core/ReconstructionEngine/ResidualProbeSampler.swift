import Foundation
import CoreGraphics

/// Decode at most two 9x9 patches and one original pixel, never three full-size
/// buffers. Point metrics use the same sRGB RGBA bytes as reconstruction evaluation.
enum ResidualProbeSampler {
    static func sample(point: ResidualProbePoint, original: CGImage, actual: CGImage,
                       result: ReconstructionResult, displayedMap: DifferenceMap? = nil) throws -> ResidualProbeSample {
        try Task.checkCancellation()
        let x = point.x, y = point.y
        let map = displayedMap ?? result.residual
        guard map.width == result.residual.width, map.height == result.residual.height,
              map.values.count == map.width * map.height else { throw DifferenceError.invalidRaster }
        guard x >= 0, y >= 0, x < result.residual.width, y < result.residual.height,
              original.width == actual.width, original.height == actual.height,
              original.width == result.image.width, original.height == result.image.height else {
            throw DifferenceError.invalidRaster
        }
        let rect = CGRect(x: max(0, x - 4), y: max(0, y - 4),
                          width: min(actual.width - 1, x + 4) - max(0, x - 4) + 1,
                          height: min(actual.height - 1, y + 4) - max(0, y - 4) + 1)
        guard let cropA = actual.cropping(to: rect), let cropR = result.image.cropping(to: rect),
              let cropO = original.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)) else {
            throw DifferenceError.invalidRaster
        }
        let a = try AnalysisRaster(image: cropA), r = try AnalysisRaster(image: cropR), o = try AnalysisRaster(image: cropO)
        let offset = ((y - Int(rect.minY)) * a.width + x - Int(rect.minX)) * 4
        let actualPixel = Array(a.rgba[offset..<(offset + 4)])
        let reconstructedPixel = Array(r.rgba[offset..<(offset + 4)])
        var mae: Float = 0, mse: Float = 0, baseline: Float = 0
        for c in 0..<3 {
            let difference = Float(reconstructedPixel[c]) / 255 - Float(actualPixel[c]) / 255
            mae += abs(difference) / 3; mse += difference * difference / 3
            baseline += abs(Float(o.rgba[c]) - Float(actualPixel[c])) / (255 * 3)
        }
        var localMAE: Float = 0, localMSE: Float = 0, localRGBA: Float = 0, maximum: Float = 0
        for i in 0..<(a.width * a.height) {
            try Task.checkCancellation()
            var rgba: Float = 0
            for c in 0..<4 {
                let difference = (Float(r.rgba[i * 4 + c]) - Float(a.rgba[i * 4 + c])) / 255
                rgba += abs(difference) / 4
                if c < 3 { localMAE += abs(difference) / 3; localMSE += difference * difference / 3 }
            }
            localRGBA += rgba; maximum = max(maximum, rgba)
        }
        var displayedSum: Float = 0, displayedMax: Float = 0
        for row in Int(rect.minY)..<Int(rect.maxY) {
            for column in Int(rect.minX)..<Int(rect.maxX) {
                let value = map.values[row * map.width + column]
                displayedSum += value; displayedMax = max(displayedMax, value)
            }
        }
        let count = Float(a.width * a.height)
        let normalized = CGPoint(x: (CGFloat(x) + 0.5) / CGFloat(actual.width), y: (CGFloat(y) + 0.5) / CGFloat(actual.height))
        let layers = result.layers.enumerated().compactMap { index, layer -> String? in
            guard layer.region.bounds.contains(CGPoint(x: CGFloat(x) + 0.5, y: CGFloat(y) + 0.5)),
                  layer.region.selection?.contains(normalized) ?? true else { return nil }
            return "图层 \(index + 1)：" + layer.steps.map { $0.kind.title }.joined(separator: " → ") + String(format: "（不透明度 %.3f%%）", layer.opacity * 100)
        }
        return ResidualProbeSample(point: point, original: o.rgba, actual: actualPixel, reconstructed: reconstructedPixel,
            displayedValue: map.values[y * map.width + x], localDisplayedMean: displayedSum / count,
            localDisplayedMaximum: displayedMax, rgbaMAE: result.residual.values[y * result.residual.width + x], rgbMAE: mae, rgbMSE: mse,
            localRGBMAE: localMAE / count, localRGBMSE: localMSE / count, localRGBAMAE: localRGBA / count,
            localMaximum: maximum, localWidth: a.width, localHeight: a.height, baselineRGBMAE: baseline, layers: layers)
    }
}
