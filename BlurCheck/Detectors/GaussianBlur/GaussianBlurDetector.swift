import Foundation

struct GaussianBlurDetector: EffectDetector {
    let kind = EffectKind.gaussianBlur
    var configuration = ReverseSearchConfiguration()

    func candidates(for input: DetectorInput) throws -> [EffectCandidate] {
        guard configuration.isValid else { throw DifferenceError.invalidRaster }
        let a = input.originalFeatures, b = input.processedFeatures
        guard a.variance > 0.00005, a.meanEdge > 0.002, a.highFrequency > 0.00000001 else { return [] }
        let edgeRetention = b.meanEdge / max(0.000001, a.meanEdge)
        let textureRetention = b.variance / max(0.000001, a.variance)
        let frequencyRetention = b.highFrequency / max(0.00000001, a.highFrequency)
        let evidence = [String(format: "边缘 / 纹理 / 高频保留比 %.3f / %.3f / %.3f", edgeRetention, textureRetention, frequencyRetention),
                        "Core Image 原图邻域模拟，粗网格定位后进行有界黄金分割搜索。"]
        let compatible = edgeRetention < 0.98 && textureRetention < 0.99 && frequencyRetention < 0.98
        let search = CandidateSearch(input: input, evidence: evidence, compatible: compatible)
        let limits = configuration.gaussianRadius
        let grid: [Float] = [0.25, 0.5, 1, 2, 3, 4, 6, 8, 12, 16, 24, 32, 48, 64]
        let coarse = Array(Set(grid.filter { limits.contains($0) } + [limits.lowerBound, limits.upperBound])).sorted()
        for radius in coarse { try search.evaluate(.gaussian(radius: radius)) }
        guard let initial = search.best, case let .gaussian(radius) = initial.parameters,
              let index = coarse.firstIndex(of: radius) else { return [] }
        let low = index > 0 ? coarse[index - 1] : limits.lowerBound
        let high = index + 1 < coarse.count ? coarse[index + 1] : limits.upperBound
        try search.refineScalar(in: low...high, iterations: configuration.scalarIterations, tolerance: 0.025) { .gaussian(radius: $0) }
        return search.results(initialError: initial.residuals.combined,
            description: "radius \(limits.lowerBound)…\(limits.upperBound) px；粗网格 + 局部黄金分割；保留最优已评估参数。",
            scalar: { if case let .gaussian(r) = $0 { return r }; return nil }, bounds: limits)
    }
}
