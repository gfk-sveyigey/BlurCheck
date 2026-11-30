import Foundation
import CoreGraphics

struct ReverseEngine {
    var configuration = ReverseSearchConfiguration()
    var calibrationModel: CalibrationModel? = nil
    /// nil for ordinary imported images; synthetic calibration must not silently
    /// claim applicability to real user photos.
    var verifiedCalibrationDomain: String? = nil

    private var detectors: [any EffectDetector] {
        [GaussianBlurDetector(configuration: configuration), SolidMaskDetector(configuration: configuration),
         AlphaMaskDetector(configuration: configuration), PixelationDetector(configuration: configuration)]
    }

    func analyze(original: CGImage, processed: CGImage, regions: [EffectRegion]) throws -> [RegionEffectAnalysis] {
        guard configuration.isValid else { throw DifferenceError.invalidRaster }
        guard original.width == processed.width, original.height == processed.height else { throw DifferenceError.sizeMismatch }
        try Task.checkCancellation()
        try AnalysisMemoryBudget.device.validate(width: original.width, height: original.height, bytesPerPixel: 24)
        var results = [RegionEffectAnalysis]()
        for region in regions {
            try Task.checkCancellation()
            let input = try DetectorInput(originalImage: original, processedImage: processed, region: region)
            if input.sampleCount < 16 {
                results.append(unknown(input, reason: "有效变化像素少于 16，无法可靠识别。")); continue
            }
            if input.hasTransparency {
                results.append(unknown(input, reason: "本阶段效果模型只支持不透明 RGB 输入；透明像素的合成方式尚未建模。")); continue
            }
            if input.baseline.mae < 0.008 {
                results.append(unknown(input, reason: "变化过小，可能是量化、轻微噪声或压缩，无法确认效果。")); continue
            }
            var candidates = [EffectCandidate]()
            for detector in detectors { candidates += try detector.candidates(for: input) }
            candidates.sort { $0.residuals.combined < $1.residuals.combined }
            let supported = candidates.filter(\.supported)
            let conclusion: EffectConclusion
            let reason: String
            if input.originalFeatures.variance < 0.00005 {
                conclusion = .unknown
                reason = "原图区域缺少纹理，遮罩颜色与透明度不可唯一辨识；只保留可计算的候选，不确认效果类型。"
            } else if let best = supported.first {
                let alternatives = supported.filter {
                    $0.parameters.kind != best.parameters.kind && $0.residuals.combined <= best.residuals.combined + 0.012
                }
                conclusion = alternatives.isEmpty ? .candidate(best.parameters.kind) : .ambiguous
                reason = alternatives.isEmpty ? "候选模型通过多特征检查；结果未经数据集置信度校准，不保证原始处理算法唯一。" :
                    "不同模型产生相近残差，不能唯一判断；保留多个候选。"
            } else {
                conclusion = .unknown
                reason = "没有单一效果模型同时满足颜色、边缘、结构、纹理及频率残差要求，或特征证据不足。可能存在其他效果或叠加。"
            }
            var result = RegionEffectAnalysis(region: input.region, conclusion: conclusion, candidates: candidates,
                reason: reason, evaluatedPixels: input.sampleCount)
            if case let .candidate(kind) = conclusion,
               let best = supported.first(where: { $0.parameters.kind == kind }) {
                result.calibration = calibrationModel?.estimate(kind: kind, matchScore: best.matchScore,
                    engineSignature: configuration.signature, verifiedDomain: verifiedCalibrationDomain)
            }
            results.append(result)
        }
        return results
    }

    private func unknown(_ input: DetectorInput, reason: String) -> RegionEffectAnalysis {
        RegionEffectAnalysis(region: input.region, conclusion: .unknown, candidates: [], reason: reason, evaluatedPixels: input.sampleCount)
    }
}
