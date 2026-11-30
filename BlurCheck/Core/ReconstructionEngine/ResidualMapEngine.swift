import Foundation
import CoreGraphics

struct ResidualVisualization: Sendable {
    let method: ResidualMethod
    let map: DifferenceMap
    let image: CGImage
}

/// Visualization only: method selection never changes inference or reconstruction.
enum ResidualMapEngine {
    static func generate(actual: CGImage, result: ReconstructionResult, method: ResidualMethod) throws -> ResidualVisualization {
        try Task.checkCancellation()
        guard actual.width == result.image.width, actual.height == result.image.height else { throw DifferenceError.sizeMismatch }
        if method == .rgbaMAE { return ResidualVisualization(method: method, map: result.residual, image: result.residualImage) }
        try AnalysisMemoryBudget.device.validate(width: actual.width, height: actual.height, bytesPerPixel: 80)
        let a = try AnalysisRaster(image: actual), b = try AnalysisRaster(image: result.image)
        var values: [Float]
        switch method {
        case .edge, .structural, .combined:
            let features = try TiledFeatureExtractor.extract(a, b)
            switch method {
            case .edge: values = features.edge
            case .structural: values = features.structural
            case .combined:
                values = [Float](repeating: 0, count: a.width * a.height)
                for i in values.indices {
                    if i % 4096 == 0 { try Task.checkCancellation() }
                    values[i] = 0.5 * features.pixel[i] + 0.2 * features.edge[i] + 0.3 * features.structural[i]
                }
            default: throw DifferenceError.invalidRaster
            }
        default:
            values = [Float](repeating: 0, count: a.width * a.height)
            let luminanceWeights: [Float] = [0.2126, 0.7152, 0.0722]
            for i in values.indices {
                if i % 4096 == 0 { try Task.checkCancellation() }
                var mae: Float = 0, mse: Float = 0, maximum: Float = 0, luminance: Float = 0
                for c in 0..<3 {
                    let delta = (Float(b.rgba[i * 4 + c]) - Float(a.rgba[i * 4 + c])) / 255
                    mae += abs(delta) / 3; mse += delta * delta / 3; maximum = max(maximum, abs(delta))
                    luminance += delta * luminanceWeights[c]
                }
                switch method {
                case .rgbMAE: values[i] = mae
                case .rgbMSE: values[i] = mse
                case .maximumChannel: values[i] = maximum
                case .luminance: values[i] = abs(luminance)
                case .rgbaMAE, .edge, .structural, .combined: throw DifferenceError.invalidRaster
                }
            }
        }
        let map = DifferenceMap(width: a.width, height: a.height, values: values)
        return ResidualVisualization(method: method, map: map, image: try HeatmapRenderer.render(map))
    }
}
