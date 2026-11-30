import Foundation
import CoreGraphics

struct GradientBlurDetector: EffectDetector {
    let kind = EffectKind.gradientBlur
    var configuration = ReverseSearchConfiguration()

    func candidates(for input: DetectorInput) throws -> [EffectCandidate] {
        let a = input.originalFeatures
        guard configuration.isValid else { throw DifferenceError.invalidRaster }
        guard input.sampleCount >= 64, a.variance > 0.00005, a.meanEdge > 0.002 else { return [] }
        let profile: BlurScaleProfile
        if let cached = input.blurProfile { profile = cached }
        else { profile = try BlurScaleProfile.estimate(input: input, limits: configuration.gaussianRadius) }
        let proposals = BlurFieldEstimator.proposals(profile: profile, width: input.original.width,
            height: input.original.height, maximum: configuration.gaussianRadius.upperBound)
        guard !proposals.isEmpty else { return [] }
        let search = CandidateSearch(input: input, evidence: [
            "分块高斯尺度拟合后，以局部半径证据求解线性/径向半径场，两端半径由回归估计，不使用固定强度作为识别结果。",
            "回归中的共享颜色斜率及偏置仅消除初始化干扰；最终必须按原始参数完整模拟，并同时评价颜色、边缘、结构、纹理和频率。",
            "可辨识局部块：\(profile.samples.count)；有界局部搜索不是全局最优或原始算法唯一证明。"
        ], compatible: profile.samples.count >= 4)
        let maximum = configuration.gaussianRadius.upperBound
        for proposal in proposals { try search.evaluate(.gradientBlur(proposal)) }
        guard let initial = search.best else { return [] }
        for scale in [Float(1), 0.4, 0.15] {
            guard let best = search.best, case let .gradientBlur(p) = best.parameters else { break }
            for value in p.variants(scale: scale, maximum: maximum) { try search.evaluate(.gradientBlur(value)) }
        }
        let uniformCandidates: [EffectCandidate]
        if let cached = input.uniformBlurCandidates { uniformCandidates = cached }
        else { uniformCandidates = try GaussianBlurDetector(configuration: configuration).candidates(for: input) }
        let uniform = uniformCandidates.map { $0.residuals.combined }.min() ?? input.baseline.combined
        return search.results(initialError: initial.residuals.combined,
            description: "稳健局部半径场回归起点，端点半径与几何局部优化；零至最大半径 \(maximum) 像素；非全局搜索。")
            .map { candidate in
                guard case let .gradientBlur(p) = candidate.parameters else { return candidate }
                let gain = uniform - candidate.residuals.combined
                let floor: Float = configuration.smallDifferencePolicy == .ignore ? 0.001 : 0
                let supported = candidate.supported && abs(p.endRadius - p.startRadius) > 0.5 && gain > max(floor, uniform * 0.05)
                return EffectCandidate(parameters: candidate.parameters, residuals: candidate.residuals,
                    improvementOverOriginal: candidate.improvementOverOriginal,
                    evidence: candidate.evidence + [String(format: "均匀高斯最优已评估误差 %.5f；渐变改善 %.5f。半径场或纹理不足时不确认渐变。", uniform, gain)],
                    supported: supported, optimization: candidate.optimization)
            }
    }
}
