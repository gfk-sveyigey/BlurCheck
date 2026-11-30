import Foundation

enum ModelEvaluator {
    static func residuals(predicted: AnalysisRaster, actual: AnalysisRaster, support: [Bool],
                          actualFeatures: EffectFeatures) throws -> ModelResiduals {
        guard predicted.width == actual.width, predicted.height == actual.height,
              support.count == actual.width * actual.height, support.contains(true) else {
            throw DifferenceError.invalidRaster
        }
        let features = try EffectFeatures.extract(predicted, support: support)
        let maps = try TiledFeatureExtractor.extract(predicted, actual)
        var mae: Double = 0, mse: Double = 0, edge: Double = 0, structural: Double = 0, n: Double = 0
        for i in support.indices where support[i] {
            if i % 4096 == 0 { try Task.checkCancellation() }
            n += 1
            for c in 0..<3 {
                let d = Double(predicted.rgba[i * 4 + c]) / 255 - Double(actual.rgba[i * 4 + c]) / 255
                mae += abs(d) / 3; mse += d * d / 3
            }
            edge += Double(maps.edge[i]); structural += Double(maps.structural[i])
        }
        n = max(1, n)
        let color = zip(features.mean, actualFeatures.mean).reduce(Float(0)) { $0 + abs($1.0 - $1.1) / 3 }
        let texture = min(1, abs(log((features.variance + 0.0001) / (actualFeatures.variance + 0.0001))) / 8)
        let frequency = zip(features.spectrum, actualFeatures.spectrum).reduce(Float(0)) { sum, pair in
            let a = log1p(1000 * pair.0), b = log1p(1000 * pair.1)
            return sum + abs(a - b) / (1 + max(a, b)) / 8
        }
        return ModelResiduals(mae: Float(mae / n), mse: Float(mse / n), color: color,
            edge: Float(edge / n), structural: Float(structural / n), texture: texture, frequency: frequency)
    }
}
