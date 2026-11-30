import Foundation
import CoreGraphics

protocol EffectDetector {
    var kind: EffectKind { get }
    func candidates(for input: DetectorInput) throws -> [EffectCandidate]
}

struct DetectorInput {
    let originalImage: CGImage
    let region: EffectRegion
    let original: AnalysisRaster
    let processed: AnalysisRaster
    let observed: AnalysisRaster // Unmodified target crop for geometric joint evaluation.
    let support: [Bool]
    let sampleCount: Int
    let originalFeatures: EffectFeatures
    let processedFeatures: EffectFeatures
    let baseline: ModelResiduals
    let smallDifferencePolicy: SmallDifferencePolicy

    init(originalImage: CGImage, processedImage: CGImage, region: EffectRegion, smallDifferencePolicy: SmallDifferencePolicy = .ignore) throws {
        guard originalImage.width == processedImage.width, originalImage.height == processedImage.height else {
            throw DifferenceError.sizeMismatch
        }
        let frame = CGRect(x: 0, y: 0, width: originalImage.width, height: originalImage.height)
        guard !region.bounds.isNull, !region.bounds.isInfinite,
              region.bounds.width > 0, region.bounds.height > 0,
              frame.contains(region.bounds), region.selection?.isValid != false else { throw DifferenceError.invalidSelection }
        try AnalysisMemoryBudget.device.validate(width: Int(region.bounds.integral.width), height: Int(region.bounds.integral.height), bytesPerPixel: 64)
        let rect = region.bounds.integral.intersection(frame)
        guard let a = originalImage.cropping(to: rect), let b = processedImage.cropping(to: rect) else {
            throw DifferenceError.invalidRaster
        }
        self.smallDifferencePolicy = smallDifferencePolicy
        self.originalImage = originalImage
        self.region = EffectRegion(id: region.id, bounds: rect, selection: region.selection)
        let original = try AnalysisRaster(image: a), observed = try AnalysisRaster(image: b)
        self.observed = observed
        self.original = original
        var support = [Bool](repeating: false, count: original.width * original.height)
        for y in 0..<original.height {
            if y % 32 == 0 { try Task.checkCancellation() }
            for x in 0..<original.width {
                let i = y * original.width + x
                let point = CGPoint(x: (rect.minX + CGFloat(x) + 0.5) / CGFloat(originalImage.width),
                                    y: (rect.minY + CGFloat(y) + 0.5) / CGFloat(originalImage.height))
                let inSelection = region.selection?.containsValidated(point) ?? true
                // Auto bounding boxes can contain unchanged pixels. Preserve the measured
                // change footprint, rather than assuming that the whole box was processed.
                var changed: Float = 0
                for c in 0..<4 { changed = max(changed, abs(Float(original.rgba[i * 4 + c]) - Float(observed.rgba[i * 4 + c])) / 255) }
                support[i] = inSelection && (region.selection != nil || changed > smallDifferencePolicy.channelThreshold)
            }
        }
        self.support = support
        // Features at a polygon/change-footprint boundary must see the same
        // untouched context on both sides, rather than other unselected effects.
        var bytes = observed.rgba
        for i in support.indices where !support[i] {
            for c in 0..<4 { bytes[i * 4 + c] = original.rgba[i * 4 + c] }
        }
        let processed = try AnalysisRaster(width: original.width, height: original.height, rgba: bytes)
        self.processed = processed
        sampleCount = support.filter { $0 }.count
        originalFeatures = try EffectFeatures.extract(original, support: support)
        processedFeatures = try EffectFeatures.extract(processed, support: support)
        if support.contains(true) {
            baseline = try ModelEvaluator.residuals(predicted: original, actual: processed, support: support,
                                                   actualFeatures: processedFeatures)
        } else {
            baseline = ModelResiduals(mae: 0, mse: 0, color: 0, edge: 0, structural: 0, texture: 0, frequency: 0)
        }
    }

    var hasTransparency: Bool {
        for i in support.indices where support[i] {
            if original.rgba[i * 4 + 3] != 255 || processed.rgba[i * 4 + 3] != 255 { return true }
        }
        return false
    }

    func evaluate(_ parameters: EffectParameters, evidence: [String], modelEvidence: Bool) throws -> EffectCandidate {
        try Task.checkCancellation()
        let predicted = try EffectSimulator.render(parameters, input: self)
        let residuals = try ModelEvaluator.residuals(predicted: predicted, actual: processed,
                                                   support: support, actualFeatures: processedFeatures)
        let improvement = 1 - residuals.combined / max(0.000001, baseline.combined)
        // Conservative engineering thresholds; these are not dataset-calibrated confidence.
        let supported = modelEvidence && processedFeatures.frequencyPatchCount > 0 && originalFeatures.frequencyPatchCount > 0 && improvement > 0.30 && residuals.mae < 0.045 &&
            residuals.edge < 0.09 && residuals.structural < 0.18 &&
            residuals.frequency < 0.18 && residuals.texture < 0.25
        return EffectCandidate(parameters: parameters, residuals: residuals,
            improvementOverOriginal: improvement, evidence: evidence + ["频域有效采样块：\(processedFeatures.frequencyPatchCount)"], supported: supported)
    }
}
