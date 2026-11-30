import Foundation

struct GradientMaskDetector: EffectDetector {
    let kind = EffectKind.gradientMask
    var configuration = ReverseSearchConfiguration()

    func candidates(for input: DetectorInput) throws -> [EffectCandidate] {
        guard configuration.isValid else { throw DifferenceError.invalidRaster }
        guard input.sampleCount >= 64, input.originalFeatures.variance > 0.00005 else { return [] }
        var estimates = [GradientEstimate]()
        for geometry in GradientEstimator.initialGeometries {
            if let estimate = try GradientEstimator.estimate(original: input.original, actual: input.processed,
                support: input.support, geometry: geometry) { estimates.append(estimate) }
        }
        estimates.sort { $0.sampleMAE < $1.sampleMAE }
        let geometrySeeds = estimates.prefix(4).map { $0.parameters.geometry }
        for geometry in geometrySeeds {
            for curve in GradientCurve.searchSeeds.dropFirst() {
                if let estimate = try GradientEstimator.estimate(original: input.original, actual: input.processed,
                    support: input.support, geometry: geometry, curve: curve) { estimates.append(estimate) }
            }
        }
        estimates.sort { $0.sampleMAE < $1.sampleMAE }
        var results = [EffectCandidate]()
        func evaluate(_ estimate: GradientEstimate) throws {
            let variationFloor: Float = configuration.smallDifferencePolicy == .ignore ? 0.02 : 0
            let compatible = estimate.parameters.endpointVariation > max(variationFloor, estimate.sampleMAE * 2)
            let candidate = try input.evaluate(.gradient(estimate.parameters), evidence: [
                "固定方向或径向几何后，联合求解两端不透明度和预乘颜色；不使用固定渐变参数。",
                "颜色与透明度同时变化，采用预乘端点线性插值，在标准色域中合成。",
                String(format: "回归采样 %d 点，平均绝对误差 %.5f；全部像素参与真实模拟评价。", estimate.sampleCount, estimate.sampleMAE),
                "近透明端点的颜色可能不可辨识，方向与端点也可能有多个解释；自由曲线、多色标或其他插值规则可能无法匹配。"
            ], modelEvidence: compatible)
            if !results.contains(where: { $0.parameters == candidate.parameters }) { results.append(candidate) }
        }
        for estimate in estimates.prefix(5) { try evaluate(estimate) }
        guard let initial = results.min(by: { $0.residuals.combined < $1.residuals.combined }) else { return [] }
        for scale in [Float(1), Float(0.35)] {
            guard let best = results.min(by: { $0.residuals.combined < $1.residuals.combined }), case let .gradient(parameters) = best.parameters else { break }
            for geometry in GradientEstimator.nearby(parameters.geometry, scale: scale) {
                if let estimate = try GradientEstimator.estimate(original: input.original, actual: input.processed,
                    support: input.support, geometry: geometry, curve: parameters.curve) { try evaluate(estimate) }
            }
        }
        results.sort { $0.residuals.combined < $1.residuals.combined }
        let trace = OptimizationTrace(initialError: initial.residuals.combined, finalError: results[0].residuals.combined,
            evaluations: results.count, searchDescription: "线性方向 / 径向中心半径候选；八参数联合回归与局部几何细化。",
            atSearchBoundary: false, nearOptimalRange: nil)
        return Array(results.prefix(3)).enumerated().map { $0.element.withOptimization($0.offset == 0 ? trace : nil) }
    }
}
