import Foundation

struct GaussianBlurDetector: EffectDetector {
    let kind = EffectKind.gaussianBlur
    var configuration = ReverseSearchConfiguration()

    func candidates(for input: DetectorInput) throws -> [EffectCandidate] {
        guard configuration.isValid else { throw DifferenceError.invalidRaster }
        let a = input.originalFeatures
        guard a.variance > 0.00005, a.meanEdge > 0.002 else { return [] }
        let profile: BlurScaleProfile
        if let cached = input.blurProfile { profile = cached }
        else { profile = try BlurScaleProfile.estimate(input: input, limits: configuration.gaussianRadius) }
        let evidence = ["分块执行已知原图的高斯尺度拟合；共享颜色斜率和通道偏置用稳健回归消去，仅用于初始化半径。",
                        "候选最终不应用隐式颜色修正，按真实高斯渲染进行颜色、边缘、结构、纹理与频率评价。",
                        "局部可辨识模糊块：\(profile.samples.count)；已评估尺度：\(profile.evaluatedScales)"]
        let search = CandidateSearch(input: input, evidence: evidence, compatible: !profile.samples.isEmpty)
        let limits = configuration.gaussianRadius
        let localRadii = profile.samples.map(\.radius).filter { limits.contains($0) }.sorted()
        var proposedRadii = profile.uniformRadii
        if !localRadii.isEmpty {
            for index in [0, localRadii.count / 2, localRadii.count - 1] { proposedRadii.append(localRadii[index]) }
        }
        let coarse = Array(Set(proposedRadii)).filter { limits.contains($0) }.sorted()
        for radius in coarse { try search.evaluate(.gaussian(radius: radius)) }
        guard let initial = search.best, case let .gaussian(radius) = initial.parameters,
              let index = coarse.firstIndex(of: radius) else { return [] }
        let low = index > 0 ? coarse[index - 1] : limits.lowerBound
        let high = index + 1 < coarse.count ? coarse[index + 1] : limits.upperBound
        try search.refineScalar(in: low...high, iterations: configuration.scalarIterations, tolerance: 0.025) { .gaussian(radius: $0) }
        return search.results(initialError: initial.residuals.combined,
            description: "模糊半径 \(limits.lowerBound)…\(limits.upperBound) 像素；稳健局部尺度初始化 + 有界黄金分割；保留最优已评估参数。",
            scalar: { if case let .gaussian(r) = $0 { return r }; return nil }, bounds: limits)
    }
}
