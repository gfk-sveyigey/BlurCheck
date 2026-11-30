import Foundation
import CoreGraphics

struct JointFit {
    let steps: [InferredEffectStep]
    let fit: ModelResiduals
    let validation: ModelResiduals
    let penalty: Float
    var objective: Float { fit.combined + penalty }
}

/// Uses geometric scope and raw observation, never the target-derived fitting mask.
/// Alternating 8x8 blocks score parameter refinement and spatial consistency.
/// Initial single-detector seeds and footprint proposals can use the full target;
/// these are NOT untouched validation samples or statistical calibration.
final class JointEvaluation {
    let input: DetectorInput
    let enabledEffects: Set<EffectKind>
    let configuration: JointSearchConfiguration
    let support: [Bool]
    let fitSupport: [Bool]
    let validationSupport: [Bool]
    let actualFeatures: EffectFeatures
    let fitFeatures: EffectFeatures
    let validationFeatures: EffectFeatures
    let baseline: JointFit
    private(set) var evaluations = 0
    private var cache: [JointFit] = []
    var exhausted: Bool { evaluations >= configuration.maximumEvaluations }
    // With suppression disabled, use relative signal strength for complexity and
    // minimum-improvement evidence, rather than a fixed absolute noise floor.
    var evidenceScale: Float {
        input.smallDifferencePolicy == .include ? min(1, baseline.fit.combined / 0.03) : 1
    }

    init(input: DetectorInput, configuration: JointSearchConfiguration, enabledEffects: Set<EffectKind> = Set(EffectKind.allCases)) throws {
        self.enabledEffects = enabledEffects
        self.input = input; self.configuration = configuration
        let w = input.original.width, h = input.original.height
        var support = [Bool](repeating: false, count: w * h)
        var fit = support, validation = support
        for y in 0..<h {
            if y % 16 == 0 { try Task.checkCancellation() }
            for x in 0..<w {
                let i = y * w + x
                let point = CGPoint(x: (input.region.bounds.minX + CGFloat(x) + 0.5) / CGFloat(input.originalImage.width),
                    y: (input.region.bounds.minY + CGFloat(y) + 0.5) / CGFloat(input.originalImage.height))
                support[i] = input.region.selection?.containsValidated(point) ?? true
                fit[i] = support[i] && (x / 8 + y / 8) % 2 == 0
                validation[i] = support[i] && !fit[i]
            }
        }
        self.support = support; fitSupport = fit; validationSupport = validation
        actualFeatures = try EffectFeatures.extract(input.observed, support: support)
        fitFeatures = try EffectFeatures.extract(input.observed, support: fit)
        validationFeatures = try EffectFeatures.extract(input.observed, support: validation)
        if fit.contains(true), validation.contains(true) {
            baseline = JointFit(steps: [],
                fit: try ModelEvaluator.residuals(predicted: input.original, actual: input.observed, support: fit, actualFeatures: fitFeatures),
                validation: try ModelEvaluator.residuals(predicted: input.original, actual: input.observed, support: validation, actualFeatures: validationFeatures), penalty: 0)
        } else {
            let zero = ModelResiduals(mae: 0, mse: 0, color: 0, edge: 0, structural: 0, texture: 0, frequency: 0)
            baseline = JointFit(steps: [], fit: zero, validation: zero, penalty: 0)
        }
    }

    func render(_ steps: [InferredEffectStep]) throws -> AnalysisRaster {
        let layers = steps.map { ReconstructionLayer(region: $0.region(in: input.region), steps: $0.effects, opacity: $0.opacity) }
        let full = try ReconstructionEngine.render(original: input.originalImage, layers: layers)
        guard let region = full.cropping(to: input.region.bounds) else { throw DifferenceError.invalidRaster }
        return try AnalysisRaster(image: region)
    }

    func prefix(beforeLayer layerIndex: Int, beforeEffect effectIndex: Int, in steps: [InferredEffectStep]) throws -> AnalysisRaster {
        var prefix = Array(steps.prefix(layerIndex))
        if effectIndex > 0 {
            var layer = steps[layerIndex]
            layer.effects = Array(layer.effects.prefix(effectIndex))
            layer.opacity = 1 // Interior pipeline exists before the group-opacity blend.
            prefix.append(layer)
        }
        if prefix.isEmpty { return input.original }
        return try render(prefix)
    }

    func evaluate(_ steps: [InferredEffectStep]) throws -> JointFit? {
        try Task.checkCancellation()
        guard !steps.isEmpty, steps.count <= configuration.maximumDepth,
              steps.allSatisfy({ $0.isValid && $0.effects.count <= configuration.maximumEffectsPerLayer && $0.effects.allSatisfy { enabledEffects.contains($0.kind) } }),
              steps.reduce(0, { $0 + $1.effects.count }) <= configuration.maximumTotalEffects else { return nil }
        if let cached = cache.first(where: { $0.steps == steps }) { return cached }
        guard !exhausted else { return nil }
        evaluations += 1
        let prediction = try render(steps)
        let extraEffects = steps.reduce(0) { $0 + max(0, $1.effects.count - 1) }
        let gradientCount = steps.flatMap(\.effects).filter { $0.kind == .gradientMask || $0.kind == .gradientBlur }.count
        let penalty = (Float(max(0, steps.count - 1)) * configuration.extraStepPenalty +
            Float(extraEffects) * configuration.additionalEffectPenalty + Float(gradientCount) * 0.001 +
            Float(steps.filter { $0.footprint != nil }.count) * configuration.footprintPenalty) * evidenceScale
        let value = JointFit(steps: steps,
            fit: try ModelEvaluator.residuals(predicted: prediction, actual: input.observed, support: fitSupport, actualFeatures: fitFeatures),
            validation: try ModelEvaluator.residuals(predicted: prediction, actual: input.observed, support: validationSupport, actualFeatures: validationFeatures), penalty: penalty)
        cache.append(value)
        return value
    }

    func fullResiduals(_ steps: [InferredEffectStep]) throws -> ModelResiduals {
        try ModelEvaluator.residuals(predicted: render(steps), actual: input.observed, support: support, actualFeatures: actualFeatures)
    }
}
