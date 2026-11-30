import Foundation
import CoreGraphics

enum JointParameterOptimizer {
    static func optimize(_ initial: JointFit, context: JointEvaluation, search: ReverseSearchConfiguration,
                         evaluationLimit: Int) throws -> JointFit {
        var best = initial
        for round in 0..<context.configuration.optimizationRounds {
            let fraction = pow(Float(0.45), Float(round))
            for layerIndex in best.steps.indices {
                for effectIndex in best.steps[layerIndex].effects.indices {
                    try Task.checkCancellation()
                    guard context.evaluations < evaluationLimit else { return best }
                    let layer = best.steps[layerIndex], parameters = layer.effects[effectIndex]
                    var proposals = variants(parameters, fraction: fraction, search: search)
                    if parameters.kind == .alphaMask || parameters.kind == .solidMask || parameters.kind == .gradientMask {
                        let prefix = try context.prefix(beforeLayer: layerIndex, beforeEffect: effectIndex, in: best.steps)
                        if case let .gradient(gradient) = parameters {
                            let geometries = [gradient.geometry] + GradientEstimator.nearby(gradient.geometry, scale: fraction)
                            for geometry in geometries.reversed() {
                                if let proposal = try GradientEstimator.estimate(original: prefix, actual: context.input.observed,
                                    support: context.fitSupport, geometry: geometry, footprint: layer.footprint, curve: gradient.curve) {
                                    proposals.insert(.gradient(proposal.parameters), at: 0)
                                }
                            }
                        } else if let proposal = try JointHypotheses.overlayProposal(prefix: prefix, input: context.input,
                            support: context.fitSupport, footprint: layer.footprint, solid: parameters.kind == .solidMask, limits: search.alpha) {
                            proposals.insert(proposal, at: 0)
                        }
                    }
                    for parameters in proposals {
                        guard context.evaluations < evaluationLimit else { return best }
                        var layers = best.steps, effects = layers[layerIndex].effects
                        effects[effectIndex] = parameters; layers[layerIndex].effects = effects
                        if let trial = try context.evaluate(layers), trial.objective < best.objective { best = trial }
                    }
                }
                for sign in [Float(-1), Float(1)] {
                    guard context.evaluations < evaluationLimit else { return best }
                    var layers = best.steps
                    layers[layerIndex].opacity = min(1, max(0.02, layers[layerIndex].opacity + sign * 0.2 * fraction))
                    if let trial = try context.evaluate(layers), trial.objective < best.objective { best = trial }
                }
                if let footprint = best.steps[layerIndex].footprint {
                    for rect in rectangles(footprint, fraction: CGFloat(fraction), width: context.input.original.width, height: context.input.original.height) {
                        guard context.evaluations < evaluationLimit else { return best }
                        var layers = best.steps; layers[layerIndex].footprint = rect
                        if let trial = try context.evaluate(layers), trial.objective < best.objective { best = trial }
                    }
                }
            }
        }
        return best
    }

    private static func variants(_ parameters: EffectParameters, fraction: Float, search: ReverseSearchConfiguration) -> [EffectParameters] {
        var result = [EffectParameters]()
        func colors(_ color: EffectColor, build: (EffectColor) -> EffectParameters) {
            for c in 0..<3 { for direction in [Float(-1), Float(1)] {
                var channels = color.components; channels[c] = min(1, max(0, channels[c] + direction * 0.12 * fraction))
                result.append(build(EffectColor(red: channels[0], green: channels[1], blue: channels[2])))
            } }
        }
        switch parameters {
        case let .gaussian(radius):
            for offset in [Float(-1), Float(1)] {
                let value = radius + offset * max(0.3, radius * 0.45) * fraction
                result.append(.gaussian(radius: min(search.gaussianRadius.upperBound, max(search.gaussianRadius.lowerBound, value))))
            }
        case let .solid(color): colors(color) { .solid(color: $0) }
        case let .alpha(color, opacity):
            for offset in [Float(-1), Float(1)] {
                result.append(.alpha(color: color, opacity: min(search.alpha.upperBound, max(search.alpha.lowerBound, opacity + offset * 0.18 * fraction))))
            }
            colors(color) { .alpha(color: $0, opacity: opacity) }
        case let .gradientBlur(blur):
            result += blur.variants(scale: fraction, maximum: search.gaussianRadius.upperBound).map { .gradientBlur($0) }
        case let .gradient(gradient):
            if gradient.curve.kind == .power {
                for sign in [Float(-1), Float(1)] {
                    var value = gradient
                    value.curve.exponent = min(10, max(0.1, value.curve.exponent + sign * 0.5 * fraction))
                    result.append(.gradient(value))
                }
            }
            for sign in [Float(-1), Float(1)] {
                var start = gradient; start.startOpacity = min(1, max(0, start.startOpacity + sign * 0.15 * fraction)); result.append(.gradient(start))
                var end = gradient; end.endOpacity = min(1, max(0, end.endOpacity + sign * 0.15 * fraction)); result.append(.gradient(end))
            }
            colors(gradient.startColor) { color in var value = gradient; value.startColor = color; return .gradient(value) }
            colors(gradient.endColor) { color in var value = gradient; value.endColor = color; return .gradient(value) }
        case let .pixelation(size, x, y):
            for delta in [-2, -1, 1, 2] {
                let newSize = min(search.pixelationBlocks.upperBound, max(search.pixelationBlocks.lowerBound, size + delta))
                result.append(.pixelation(blockSize: newSize, offsetX: x % newSize, offsetY: y % newSize))
            }
            for delta in [-1, 1] {
                result.append(.pixelation(blockSize: size, offsetX: (x + delta + size) % size, offsetY: y))
                result.append(.pixelation(blockSize: size, offsetX: x, offsetY: (y + delta + size) % size))
            }
        }
        return result
    }

    private static func rectangles(_ rect: CGRect, fraction: CGFloat, width: Int, height: Int) -> [CGRect] {
        let dx = max(1 / CGFloat(width), fraction / 16), dy = max(1 / CGFloat(height), fraction / 16)
        var result = [CGRect]()
        for axis in 0..<4 { for sign in [CGFloat(-1), CGFloat(1)] {
            var left = rect.minX, top = rect.minY, right = rect.maxX, bottom = rect.maxY
            switch axis {
            case 0: left += sign * dx
            case 1: top += sign * dy
            case 2: right += sign * dx
            default: bottom += sign * dy
            }
            left = max(0, left); top = max(0, top); right = min(1, right); bottom = min(1, bottom)
            if right - left >= 2 / CGFloat(width) && bottom - top >= 2 / CGFloat(height) {
                result.append(CGRect(x: left, y: top, width: right - left, height: bottom - top))
            }
        } }
        return result
    }
}
