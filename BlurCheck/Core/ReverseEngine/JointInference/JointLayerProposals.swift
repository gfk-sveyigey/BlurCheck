import Foundation
import CoreGraphics

/// Proposes both adding an effect inside an existing layer and adding a new layer.
/// These are evaluated as different rendered models, including group opacity.
enum JointLayerProposals {
    static func extensions(of parent: JointFit, context: JointEvaluation, seeds: [EffectParameters],
                           footprints: [CGRect?], search: ReverseSearchConfiguration) throws -> [[InferredEffectStep]] {
        var insideByKind = [EffectKind: [[InferredEffectStep]]]()
        var outside = [[InferredEffectStep]]()
        let settings = context.configuration
        for index in parent.steps.indices where parent.steps[index].effects.count < settings.maximumEffectsPerLayer {
            let layer = parent.steps[index]
            let prefix = try context.prefix(beforeLayer: index, beforeEffect: layer.effects.count, in: parent.steps)
            let proposed = try conditioned(seeds: seeds, prefix: prefix, footprint: layer.footprint, context: context, search: search)
            for parameters in proposed {
                // An opaque fill inside a layer would erase its existing pipeline.
                if parameters.kind == .solidMask { continue }
                if let last = layer.effects.last, last.kind == parameters.kind && [EffectKind.gaussianBlur, .alphaMask].contains(last.kind) { continue }
                var layers = parent.steps
                layers[index].effects = layer.effects + [parameters]
                insideByKind[parameters.kind, default: []].append(layers)
            }
        }
        if parent.steps.count < settings.maximumDepth {
            let prefix = try context.render(parent.steps)
            for footprint in footprints {
                let proposed = try conditioned(seeds: seeds, prefix: prefix, footprint: footprint, context: context, search: search)
                for parameters in proposed {
                    for opacity in [Float(1), Float(0.6)] {
                        if parameters.kind == .solidMask && footprint == nil && opacity == 1 { continue }
                        var layer = InferredEffectStep(parameters: parameters, footprint: footprint)
                        layer.opacity = opacity
                        outside.append(parent.steps + [layer])
                    }
                }
            }
        }
        let inside = interleave(insideByKind)
        outside = balanced(outside)
        var result = [[InferredEffectStep]]()
        for i in 0..<max(inside.count, outside.count) {
            if i < inside.count { result.append(inside[i]) }
            if i < outside.count { result.append(outside[i]) }
        }
        return result
    }

    /// Fair structural budget across appended effect families: a fill or overlay
    /// regression must not consume the entire expansion before blur is evaluated.
    private static func balanced(_ proposals: [[InferredEffectStep]]) -> [[InferredEffectStep]] {
        var groups = [EffectKind: [[InferredEffectStep]]]()
        for proposal in proposals {
            guard let kind = proposal.last?.effects.last?.kind else { continue }
            groups[kind, default: []].append(proposal)
        }
        return interleave(groups)
    }

    private static func interleave(_ groups: [EffectKind: [[InferredEffectStep]]]) -> [[InferredEffectStep]] {
        let count = groups.values.map(\.count).max() ?? 0
        var result = [[InferredEffectStep]]()
        for rank in 0..<count {
            for kind in EffectKind.allCases {
                if let group = groups[kind], rank < group.count { result.append(group[rank]) }
            }
        }
        return result
    }

    private static func conditioned(seeds: [EffectParameters], prefix: AnalysisRaster, footprint: CGRect?,
                                    context: JointEvaluation, search: ReverseSearchConfiguration) throws -> [EffectParameters] {
        var result = seeds
        for solid in [false, true] {
            guard search.enabledEffects.contains(solid ? .solidMask : .alphaMask) else { continue }
            if let overlay = try JointHypotheses.overlayProposal(prefix: prefix, input: context.input,
                support: context.fitSupport, footprint: footprint, solid: solid, limits: search.alpha) { result.insert(overlay, at: 0) }
        }
        let gradientsToFit = seeds.compactMap { parameters -> GradientMaskParameters? in
            if case let .gradient(value) = parameters { return value }; return nil
        }
        var gradients = [EffectParameters]()
        for seed in gradientsToFit.prefix(2) {
            if let estimate = try GradientEstimator.estimate(original: prefix, actual: context.input.observed,
                support: context.fitSupport, geometry: seed.geometry, footprint: footprint, curve: seed.curve) { gradients.append(.gradient(estimate.parameters)) }
        }
        result.insert(contentsOf: gradients, at: 0)
        var unique = [EffectParameters]()
        for value in result where !unique.contains(value) { unique.append(value) }
        return unique.filter { search.enabledEffects.contains($0.kind) }
    }
}
