import Foundation

struct ReverseSearchConfiguration: Sendable {
    var enabledEffects = Set(EffectKind.allCases)
    var gaussianRadius: ClosedRange<Float> = 0.25...64
    var alpha: ClosedRange<Float> = 0.02...0.985
    var scalarIterations = 10
    var optimizeColor = true
    var pixelationBlocks: ClosedRange<Int> = 2...64
    var joint = JointSearchConfiguration()
    var smallDifferencePolicy = SmallDifferencePolicy.ignore

    var signature: String {
        "reverse-v13-robust-alpha|effects=\(enabledEffects.map(\.rawValue).sorted().joined(separator: ","))|metrics-v1|support-geometry-v2|radius=\(gaussianRadius.lowerBound):\(gaussianRadius.upperBound)|alpha=\(alpha.lowerBound):\(alpha.upperBound)|iterations=\(scalarIterations)|color=\(optimizeColor)|blocks=\(pixelationBlocks.lowerBound):\(pixelationBlocks.upperBound)|smallDiff=\(smallDifferencePolicy.rawValue)|\(joint.signature)"
    }
    var isValid: Bool {
        !enabledEffects.isEmpty && joint.isValid && pixelationBlocks.lowerBound >= 2 && pixelationBlocks.upperBound <= 128 &&
        gaussianRadius.lowerBound.isFinite && gaussianRadius.upperBound.isFinite &&
        gaussianRadius.lowerBound > 0 && gaussianRadius.upperBound <= 512 &&
        alpha.lowerBound.isFinite && alpha.upperBound.isFinite && alpha.lowerBound > 0 && alpha.upperBound < 1 && (0...32).contains(scalarIterations)
    }
}

struct OptimizationTrace: Sendable {
    let initialError: Float
    let finalError: Float
    let evaluations: Int
    let searchDescription: String
    let atSearchBoundary: Bool
    let nearOptimalRange: ClosedRange<Float>?
    // This is a range among evaluated fits, never a statistical confidence interval.
}

/// Bounded, deterministic search. Always retains the best evaluated seed.
final class CandidateSearch {
    private(set) var evaluated: [EffectCandidate] = []
    private let input: DetectorInput
    private let evidence: [String]
    private let compatible: Bool

    init(input: DetectorInput, evidence: [String], compatible: Bool) {
        self.input = input; self.evidence = evidence; self.compatible = compatible
    }

    @discardableResult
    func evaluate(_ parameters: EffectParameters) throws -> EffectCandidate {
        try Task.checkCancellation()
        if let existing = evaluated.first(where: { $0.parameters == parameters }) { return existing }
        let candidate = try input.evaluate(parameters, evidence: evidence, modelEvidence: compatible)
        evaluated.append(candidate)
        return candidate
    }

    var best: EffectCandidate? { evaluated.min { $0.residuals.combined < $1.residuals.combined } }

    func refineScalar(in bounds: ClosedRange<Float>, iterations: Int, tolerance: Float,
                      parameters: (Float) throws -> EffectParameters) throws {
        var low = bounds.lowerBound, high = bounds.upperBound
        guard high - low > tolerance else { return }
        let ratio: Float = 0.61803398875
        var x1 = high - ratio * (high - low), x2 = low + ratio * (high - low)
        var c1 = try evaluate(parameters(x1)), c2 = try evaluate(parameters(x2))
        for _ in 0..<iterations {
            try Task.checkCancellation()
            if high - low <= tolerance { break }
            if c1.residuals.combined <= c2.residuals.combined {
                high = x2; x2 = x1; c2 = c1
                x1 = high - ratio * (high - low)
                c1 = try evaluate(parameters(x1))
            } else {
                low = x1; x1 = x2; c1 = c2
                x2 = low + ratio * (high - low)
                c2 = try evaluate(parameters(x2))
            }
        }
    }

    func refineColor() throws {
        // Two bounded coordinate passes, with re-evaluation of the full objective.
        let steps: [Float] = [2.0 / 255, 0.5 / 255]
        for step in steps {
            for channel in 0..<3 {
                guard let base = best else { return }
                let color: EffectColor
                let opacity: Float?
                switch base.parameters {
                case let .solid(value): color = value; opacity = nil
                case let .alpha(value, alpha): color = value; opacity = alpha
                case .gaussian, .pixelation, .gradient, .gradientBlur: return
                }
                let directions: [Float] = [-1, 1]
                for direction in directions {
                    var components = color.components
                    components[channel] = min(1, max(0, components[channel] + direction * step))
                    let candidate = EffectColor(red: components[0], green: components[1], blue: components[2])
                    if let opacity { try evaluate(.alpha(color: candidate, opacity: opacity)) }
                    else { try evaluate(.solid(color: candidate)) }
                }
            }
        }
    }

    func results(initialError: Float, description: String, scalar: ((EffectParameters) -> Float?)? = nil,
                 bounds: ClosedRange<Float>? = nil) -> [EffectCandidate] {
        let sorted = evaluated.sorted { $0.residuals.combined < $1.residuals.combined }
        guard let best = sorted.first else { return [] }
        let values = sorted.filter { $0.residuals.combined <= best.residuals.combined + 0.002 }
            .compactMap { scalar?($0.parameters) }
        let range: ClosedRange<Float>? = values.isEmpty ? nil : values.min()!...values.max()!
        var boundary = false
        if let bounds, let value = scalar?(best.parameters) {
            let tolerance = max(0.0001, (bounds.upperBound - bounds.lowerBound) * 0.001)
            boundary = value <= bounds.lowerBound + tolerance || value >= bounds.upperBound - tolerance
        }
        let trace = OptimizationTrace(initialError: initialError, finalError: best.residuals.combined,
            evaluations: evaluated.count, searchDescription: description, atSearchBoundary: boundary, nearOptimalRange: range)
        return Array(sorted.prefix(3)).enumerated().map { index, candidate in
            candidate.withOptimization(index == 0 ? trace : nil)
        }
    }
}
