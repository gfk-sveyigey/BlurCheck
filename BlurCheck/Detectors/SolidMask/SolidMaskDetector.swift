import Foundation

struct SolidMaskDetector: EffectDetector {
    let kind = EffectKind.solidMask
    var configuration = ReverseSearchConfiguration()

    func candidates(for input: DetectorInput) throws -> [EffectCandidate] {
        guard configuration.isValid else { throw DifferenceError.invalidRaster }
        let actual = input.processedFeatures, original = input.originalFeatures
        let edgeRatio = actual.meanEdge / max(0.000001, original.meanEdge)
        let highRatio = actual.highFrequency / max(0.00000001, original.highFrequency)
        let compatible = actual.variance < 0.0016 && actual.meanEdge < max(0.008, original.meanEdge * 0.2) &&
            (actual.highFrequency < 0.000001 || highRatio < 0.2)
        let search = CandidateSearch(input: input, evidence: [
            String(format: "颜色方差 %.6f；边缘 / 高频保留比 %.3f / %.3f", actual.variance, edgeRatio, highRatio),
            "颜色均值和中位数作为独立种子，再对 RGB 执行有界坐标搜索。"
        ], compatible: compatible)
        for color in try ColorEstimator.seeds(input: input, alpha: 1) { try search.evaluate(.solid(color: color)) }
        guard let initial = search.best else { return [] }
        if configuration.optimizeColor { try search.refineColor() }
        return search.results(initialError: initial.residuals.combined, description: "encoded sRGB 各通道 0…1；均值/中位数 + 两轮坐标优化。")
    }
}
