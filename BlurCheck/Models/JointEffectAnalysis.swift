import Foundation
import CoreGraphics

/// Optional footprint is normalized inside the parent logical region, not the image.
/// nil means the entire parent. The user's polygon remains an additional clip.
struct InferredEffectStep: Equatable, Sendable {
    var parameters: EffectParameters
    var footprint: CGRect? = nil
    var additionalEffects: [EffectParameters] = []
    var opacity: Float = 1
    var effects: [EffectParameters] {
        get { [parameters] + additionalEffects }
        set {
            guard let first = newValue.first else { return }
            parameters = first; additionalEffects = Array(newValue.dropFirst())
        }
    }

    var description: String {
        let mask = footprint.map { String(format: "局部矩形 (%.3f, %.3f, %.3f, %.3f)",
            $0.minX, $0.minY, $0.width, $0.height) } ?? "整个选区"
        return effects.map { $0.kind.title + " · " + $0.description }.joined(separator: " → ") +
            String(format: "；图层不透明度 %.3f%%；", opacity * 100) + mask
    }

    func region(in parent: EffectRegion) -> EffectRegion {
        guard let footprint else { return parent }
        let bounds = CGRect(x: parent.bounds.minX + footprint.minX * parent.bounds.width,
            y: parent.bounds.minY + footprint.minY * parent.bounds.height,
            width: footprint.width * parent.bounds.width, height: footprint.height * parent.bounds.height)
            .integral.intersection(parent.bounds)
        return EffectRegion(bounds: bounds, selection: parent.selection)
    }

    var isValid: Bool {
        guard effects.allSatisfy(\.isValid), opacity.isFinite, opacity > 0, opacity <= 1 else { return false }
        guard let footprint else { return true }
        return !footprint.isNull && !footprint.isInfinite && footprint.width > 0 && footprint.height > 0 &&
            CGRect(x: 0, y: 0, width: 1, height: 1).contains(footprint)
    }
}

struct JointEffectCandidate: Identifiable, Sendable {
    let id = UUID()
    let steps: [InferredEffectStep]
    let residuals: ModelResiduals // Fit split only.
    let validationResiduals: ModelResiduals // Spatial consistency subset, not independent validation.
    let fullRegionResiduals: ModelResiduals
    let penalizedError: Float
    let improvementOverOriginal: Float
    let improvementOverSingle: Float
    let minimumAblationGain: Float
    let supported: Bool
    let evidence: [String]
    let optimization: OptimizationTrace
    var orderDescription: String {
        steps.enumerated().map { index, layer in
            "图层 \(index + 1)[" + layer.effects.map { $0.kind.title }.joined(separator: " → ") + "]"
        }.joined(separator: " → ")
    }
    var matchScore: Double { 1 / (1 + 20 * Double(penalizedError)) } // Not a probability.

    func layers(in parent: EffectRegion) -> [ReconstructionLayer] {
        steps.map { ReconstructionLayer(region: $0.region(in: parent), steps: $0.effects, opacity: $0.opacity) }
    }
}

struct JointSearchReport: Sendable {
    let candidates: [JointEffectCandidate]
    let evaluations: Int
    let budgetExhausted: Bool
    let message: String
}

struct JointSearchConfiguration: Sendable {
    var enabled = true
    var maximumDepth = 3
    var maximumEffectsPerLayer = 3
    var maximumTotalEffects = 6
    var beamWidth = 6
    var maximumEvaluations = 600
    var optimizationRounds = 2
    var maximumFootprints = 3 // Whole region + at most two rectangles.
    var extraStepPenalty: Float = 0.002
    var footprintPenalty: Float = 0.001
    var additionalEffectPenalty: Float = 0.0015
    var minimumSingleGain: Float = 0.003
    var ambiguityTolerance: Float = 0.004
    var isValid: Bool {
        (1...3).contains(maximumDepth) && (1...3).contains(maximumEffectsPerLayer) &&
        (2...9).contains(maximumTotalEffects) && (1...8).contains(beamWidth) &&
        (64...2000).contains(maximumEvaluations) && (1...4).contains(optimizationRounds) &&
        (1...5).contains(maximumFootprints) && extraStepPenalty.isFinite && extraStepPenalty >= 0 &&
        additionalEffectPenalty.isFinite && additionalEffectPenalty >= 0 && footprintPenalty.isFinite && footprintPenalty >= 0 && minimumSingleGain.isFinite && minimumSingleGain > 0 &&
        ambiguityTolerance.isFinite && ambiguityTolerance >= 0
    }
    var signature: String {
        "joint-v2|\(enabled)|depth=\(maximumDepth)|perLayer=\(maximumEffectsPerLayer)|total=\(maximumTotalEffects)|effectPenalty=\(additionalEffectPenalty)|beam=\(beamWidth)|eval=\(maximumEvaluations)|rounds=\(optimizationRounds)|masks=\(maximumFootprints)|penalty=\(extraStepPenalty):\(footprintPenalty)|gain=\(minimumSingleGain)|ambiguity=\(ambiguityTolerance)"
    }
}
