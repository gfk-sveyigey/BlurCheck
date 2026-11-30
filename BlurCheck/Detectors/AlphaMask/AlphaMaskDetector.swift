import Foundation

struct AlphaMaskDetector: EffectDetector {
    let kind = EffectKind.alphaMask
    var configuration = ReverseSearchConfiguration()

    func candidates(for input: DetectorInput) throws -> [EffectCandidate] {
        guard configuration.isValid else { throw DifferenceError.invalidRaster }
        // Least squares: processed[c] = transmission * original[c] + intercept[c].
        // A common slope across channels identifies a uniform alpha overlay.
        let n = Double(input.sampleCount)
        guard n >= 16, input.originalFeatures.variance > 0.00005 else { return [] }
        let meanA = input.originalFeatures.mean.map(Double.init), meanB = input.processedFeatures.mean.map(Double.init)
        var xx = 0.0, xy = 0.0, yy = 0.0
        for i in input.support.indices where input.support[i] {
            if i % 4096 == 0 { try Task.checkCancellation() }
            for c in 0..<3 {
                let a = Double(input.original.rgba[i * 4 + c]) / 255 - meanA[c]
                let b = Double(input.processed.rgba[i * 4 + c]) / 255 - meanB[c]
                xx += a * a; xy += a * b; yy += b * b
            }
        }
        guard xx > 0.000001 else { return [] }
        let transmission = xy / xx
        let estimate = Float(1 - transmission)
        // Near-opaque overlays cannot be robustly separated from an opaque mask.
        guard estimate >= 0.02, estimate <= 0.985, transmission > 0 else { return [] }
        let correlation = xy / max(0.00000001, sqrt(xx * yy))
        var regressionResidual = 0.0
        for i in input.support.indices where input.support[i] {
            for c in 0..<3 {
                let predicted = transmission * (Double(input.original.rgba[i * 4 + c]) / 255 - meanA[c]) + meanB[c]
                regressionResidual += abs(predicted - Double(input.processed.rgba[i * 4 + c]) / 255) / (3 * n)
            }
        }
        let textureRatio = input.processedFeatures.variance / max(0.000001, input.originalFeatures.variance)
        let edgeRatio = input.processedFeatures.meanEdge / max(0.000001, input.originalFeatures.meanEdge)
        let frequencyRatio = input.processedFeatures.highFrequency / max(0.00000001, input.originalFeatures.highFrequency)
        let compatible = correlation > 0.90 && regressionResidual < 0.03 && textureRatio < 1.03 && edgeRatio < 1.03 && frequencyRatio < 1.1
        let limits = configuration.alpha
        let search = CandidateSearch(input: input, evidence: [
            String(format: "RGB 共享斜率相关系数 %.4f；线性回归残差 %.5f", correlation, regressionResidual),
            String(format: "纹理 / 边缘 / 高频保留比 %.3f / %.3f / %.3f", textureRatio, edgeRatio, frequencyRatio),
            "均匀 alpha、均匀颜色、encoded sRGB source-over；回归种子 + 有界 alpha 搜索 + RGB 坐标优化。"
        ], compatible: compatible)
        let alphaSeeds: [Float] = [limits.lowerBound, limits.upperBound, estimate,
                                  estimate - 0.05, estimate - 0.02, estimate + 0.02, estimate + 0.05]
        let alphas = Array(Set(alphaSeeds.map { min(limits.upperBound, max(limits.lowerBound, $0)) })).sorted()
        for alpha in alphas {
            for color in try ColorEstimator.seeds(input: input, alpha: alpha) {
                try search.evaluate(.alpha(color: color, opacity: alpha))
            }
        }
        guard let initial = search.best, case let .alpha(_, seedAlpha) = initial.parameters else { return [] }
        let index = alphas.firstIndex(of: seedAlpha)!
        let low = index > 0 ? alphas[index - 1] : limits.lowerBound
        let high = index + 1 < alphas.count ? alphas[index + 1] : limits.upperBound
        try search.refineScalar(in: low...high, iterations: configuration.scalarIterations, tolerance: 0.0005) { alpha in
            .alpha(color: ColorEstimator.leastSquares(input: input, alpha: alpha), opacity: alpha)
        }
        if configuration.optimizeColor { try search.refineColor() }
        return search.results(initialError: initial.residuals.combined,
            description: "alpha \(limits.lowerBound)…\(limits.upperBound)；共享斜率种子 + 局部黄金分割；RGB 坐标优化。",
            scalar: { if case let .alpha(_, alpha) = $0 { return alpha }; return nil }, bounds: limits)
    }
}
