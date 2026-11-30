import Foundation

struct AlphaMaskDetector: EffectDetector {
    let kind = EffectKind.alphaMask
    var configuration = ReverseSearchConfiguration()

    func candidates(for input: DetectorInput) throws -> [EffectCandidate] {
        guard configuration.isValid else { throw DifferenceError.invalidRaster }
        guard let fit = try AlphaMaskEstimator.estimate(original: input.original, actual: input.observed,
            support: input.support, limits: configuration.alpha),
            case let .alpha(_, estimate) = fit.parameters else { return [] }
        // Broad support is required: robust fitting must not explain a tiny subset
        // of a mixed region and silently ignore everything else.
        let compatible = fit.inlierFraction >= 0.85 && fit.robustError < 0.025 && fit.transmission >= 0.015
        let limits = configuration.alpha
        let search = CandidateSearch(input: input, evidence: [
            String(format: "有物理约束的稳健拟合：采样 %d，Huber 损失 %.6f，近似一致像素 %.1f%%", fit.sampleCount, fit.robustError, fit.inlierFraction * 100),
            "按透明度投影求解有界预乘颜色，局部异常像素降权；最终全部选区像素参与多指标重建评价。",
            "模型只描述均匀标准色域透明遮罩；模糊叠加由联合链使用实际前缀重新拟合，不把对比度降低直接认作透明度。"
        ], compatible: compatible)
        try search.evaluate(fit.parameters)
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
            description: "不透明度 \(limits.lowerBound)…\(limits.upperBound)；有界稳健变量投影种子 + 局部黄金分割；颜色通道优化。",
            scalar: { if case let .alpha(_, alpha) = $0 { return alpha }; return nil }, bounds: limits)
    }
}
