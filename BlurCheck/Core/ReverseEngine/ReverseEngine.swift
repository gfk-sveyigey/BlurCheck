import Foundation
import CoreGraphics

struct ReverseEngine {
    var configuration = ReverseSearchConfiguration()
    var calibrationModel: CalibrationModel? = nil
    /// nil for ordinary imported images; synthetic calibration must not silently
    /// claim applicability to real user photos.
    var verifiedCalibrationDomain: String? = nil

    private var detectors: [any EffectDetector] {
        let all: [any EffectDetector] = [GaussianBlurDetector(configuration: configuration), SolidMaskDetector(configuration: configuration),
         AlphaMaskDetector(configuration: configuration), PixelationDetector(configuration: configuration),
         GradientMaskDetector(configuration: configuration), GradientBlurDetector(configuration: configuration)]
        return all.filter { configuration.enabledEffects.contains($0.kind) }
    }

    func analyze(original: CGImage, processed: CGImage, regions: [EffectRegion]) throws -> [RegionEffectAnalysis] {
        guard configuration.isValid else { throw DifferenceError.invalidRaster }
        guard original.width == processed.width, original.height == processed.height else { throw DifferenceError.sizeMismatch }
        try Task.checkCancellation()
        try AnalysisMemoryBudget.device.validate(width: original.width, height: original.height, bytesPerPixel: 24)
        var results = [RegionEffectAnalysis]()
        for region in regions {
            try Task.checkCancellation()
            var input = try DetectorInput(originalImage: original, processedImage: processed, region: region, smallDifferencePolicy: configuration.smallDifferencePolicy)
            if input.sampleCount < 16 {
                results.append(unknown(input, reason: "有效变化像素少于 16，无法可靠识别。")); continue
            }
            if input.hasTransparency {
                results.append(unknown(input, reason: "本阶段效果模型只支持不透明彩色输入；透明像素的合成方式尚未建模。")); continue
            }
            if input.baseline.mae == 0 {
                results.append(unknown(input, reason: "所选范围内没有可建模的颜色变化，无法据此推断处理效果。")); continue
            }
            if configuration.smallDifferencePolicy.ignoresSmallDifferences && input.baseline.mae < configuration.smallDifferencePolicy.meanDifferenceThreshold {
                results.append(unknown(input, reason: "变化过小，可能是量化、轻微噪声或压缩，无法确认效果。")); continue
            }
            if configuration.enabledEffects.contains(.gaussianBlur) || configuration.enabledEffects.contains(.gradientBlur) {
                input.blurProfile = try BlurScaleProfile.estimate(input: input, limits: configuration.gaussianRadius)
            }
            var candidates = [EffectCandidate]()
            var diagnostics = [String]()
            for detector in detectors {
                let evaluated = try detector.candidates(for: input)
                if detector.kind == .gaussianBlur { input.uniformBlurCandidates = evaluated }
                candidates += evaluated
                if evaluated.isEmpty {
                    diagnostics.append(detector.kind.title + "：没有可评估候选；局部样本、可辨识性或模型参数求解条件不足。")
                } else if let best = evaluated.min(by: { $0.residuals.combined < $1.residuals.combined }), !evaluated.contains(where: \.supported) {
                    diagnostics.append(detector.kind.title + "：" + ModelAcceptance.rejectionSummary(candidate: best))
                } else { diagnostics.append(detector.kind.title + "：存在满足模型检查的候选。") }
            }
            candidates.sort { $0.residuals.combined < $1.residuals.combined }
            let supported = candidates.filter(\.supported)
            var conclusion: EffectConclusion
            var reason: String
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
            let joint: JointSearchReport
            if !configuration.joint.enabled {
                joint = JointSearchReport(candidates: [], evaluations: 0, budgetExhausted: false, message: "联合推断已关闭。")
            } else if input.originalFeatures.variance < 0.00005 {
                joint = JointSearchReport(candidates: [], evaluations: 0, budgetExhausted: false, message: "原图缺少纹理，联合参数不可辨识，未追加层。")
            } else if configuration.smallDifferencePolicy.ignoresSmallDifferences, input.support.allSatisfy({ $0 }), let single = supported.first, single.residuals.combined < 0.001 {
                joint = JointSearchReport(candidates: [], evaluations: 0, budgetExhausted: false,
                    message: "完整范围已有近零残差单效果解释，未搜索额外层；不代表原流程没有叠加。")
            } else {
                do {
                    joint = try JointInferenceEngine.infer(input: input, singles: candidates, search: configuration)
                } catch ReconstructionError.unsupportedTransparency {
                    joint = JointSearchReport(candidates: [], evaluations: 0, budgetExhausted: false,
                        message: "完整渲染上下文含透明像素，当前联合模型不支持；保留单效果结果，不确认叠加。")
                }
            }
            let jointSupported = joint.candidates.filter(\.supported).sorted { $0.penalizedError < $1.penalizedError }
            if let best = jointSupported.first {
                let alternatives = jointSupported.dropFirst().filter {
                    ($0.steps.map { $0.effects.map(\.kind) } != best.steps.map { $0.effects.map(\.kind) } ||
                     $0.steps.map(\.footprint) != best.steps.map(\.footprint)) &&
                    $0.penalizedError <= best.penalizedError + configuration.joint.ambiguityTolerance &&
                    $0.validationResiduals.combined <= best.validationResiduals.combined + configuration.joint.ambiguityTolerance
                }
                conclusion = alternatives.isEmpty ? .compositeCandidate : .ambiguous
                reason = alternatives.isEmpty ? "叠加候选在拟合块和空间复核块均优于单效果基线，并通过图层及层内效果消融；参数和顺序仍不是原始流程唯一证明。" :
                    "多个效果顺序或作用范围给出相近的空间复核残差，保留联合候选，无法唯一判定。"
            }
            if conclusion == .unknown { reason += " " + joint.message }
            var result = RegionEffectAnalysis(region: input.region, conclusion: conclusion, candidates: candidates,
                reason: reason, evaluatedPixels: input.sampleCount)
            result.detectorDiagnostics = diagnostics
            result.jointSearch = joint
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
