import Foundation
import CoreGraphics

struct GradientBlurDetector: EffectDetector {
    let kind = EffectKind.gradientBlur
    var configuration = ReverseSearchConfiguration()

    func candidates(for input: DetectorInput) throws -> [EffectCandidate] {
        let a = input.originalFeatures, b = input.processedFeatures
        guard configuration.isValid else { throw DifferenceError.invalidRaster }
        guard input.sampleCount >= 64, a.variance > 0.00005, a.meanEdge > 0.002,
              a.highFrequency > 0.00000001 else { return [] }
        let compatible = b.meanEdge < a.meanEdge * 0.99 && b.highFrequency < a.highFrequency * 0.99
        let search = CandidateSearch(input: input, evidence: [
            "用线性或径向位置函数生成高斯半径场；在固定高斯尺度空间中按方差插值模拟，不以颜色差直接换算半径。",
            "同时评价颜色、边缘、结构、纹理和频率；与原图及均匀高斯模型比较。",
            "有限几何起点与局部搜索，不保证全局最优；此近似不能等同所有软件的可变核模糊。"
        ], compatible: compatible)
        let maximum = configuration.gaussianRadius.upperBound
        let geometries: [GradientGeometry] = [
            .linear(angle: 0, start: 0, end: 1), .linear(angle: .pi / 2, start: 0, end: 1),
            .linear(angle: .pi, start: 0, end: 1), .linear(angle: -.pi / 2, start: 0, end: 1),
            .radial(center: CGPoint(x: 0.5, y: 0.5), radius: 1)
        ]
        for geometry in geometries {
            for radius in [Float(4), 12, 32] {
                try search.evaluate(.gradientBlur(GradientBlurParameters(geometry: geometry, startRadius: 0, endRadius: min(maximum, radius))))
            }
            if case .radial = geometry {
                try search.evaluate(.gradientBlur(GradientBlurParameters(geometry: geometry, startRadius: min(maximum, 12), endRadius: 0)))
            }
        }
        guard let initial = search.best else { return [] }
        for scale in [Float(1), 0.4, 0.15] {
            guard let best = search.best, case let .gradientBlur(p) = best.parameters else { break }
            for value in p.variants(scale: scale, maximum: maximum) { try search.evaluate(.gradientBlur(value)) }
        }
        let uniform = try GaussianBlurDetector(configuration: configuration).candidates(for: input).map { $0.residuals.combined }.min() ?? input.baseline.combined
        return search.results(initialError: initial.residuals.combined,
            description: "线性四方向 / 中心径向起点，端点半径与几何局部优化；零至最大半径 \(maximum) 像素；非全局搜索。")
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
