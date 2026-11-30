import Foundation
import CoreGraphics

enum JointHypotheses {
    static func parameterSeeds(input: DetectorInput, singles: [EffectCandidate], configuration: ReverseSearchConfiguration) throws -> [EffectParameters] {
        var seeds = [EffectParameters]()
        for kind in EffectKind.allCases {
            if let best = singles.first(where: { $0.parameters.kind == kind }) { seeds.append(best.parameters) }
        }
        // Multi-start hypotheses, not answers: every value must be rendered/scored.
        if configuration.enabledEffects.contains(.gradientMask), !seeds.contains(where: { $0.kind == .gradientMask }) {
            for geometry in [GradientGeometry.linear(angle: 0, start: 0, end: 1), .linear(angle: .pi / 2, start: 0, end: 1), .radial(center: CGPoint(x: 0.5, y: 0.5), radius: 1)] {
                if let estimate = try GradientEstimator.estimate(original: input.original, actual: input.processed,
                    support: input.support, geometry: geometry) { seeds.append(.gradient(estimate.parameters)) }
            }
        }
        let localRadii = input.blurProfile?.samples.map(\.radius).sorted() ?? []
        let radii: [Float]
        if localRadii.isEmpty { radii = [1, 4, 12] }
        else { radii = [localRadii[0], localRadii[localRadii.count / 2], localRadii[localRadii.count - 1]] }
        for radius in radii {
            let r = min(configuration.gaussianRadius.upperBound, max(configuration.gaussianRadius.lowerBound, radius))
            let value = EffectParameters.gaussian(radius: r)
            if !seeds.contains(value) { seeds.append(value) }
        }
        let mean = input.processedFeatures.mean
        let color = EffectColor(red: mean[0], green: mean[1], blue: mean[2])
        let alphas: [Float] = [0.3, 0.7]
        for alpha in alphas {
            let value = EffectParameters.alpha(color: color, opacity: min(configuration.alpha.upperBound, max(configuration.alpha.lowerBound, alpha)))
            if !seeds.contains(value) { seeds.append(value) }
        }
        if !seeds.contains(where: { $0.kind == .solidMask }) { seeds.append(.solid(color: color)) }
        return seeds.filter { configuration.enabledEffects.contains($0.kind) }
    }

    static func footprints(context: JointEvaluation, singleFits: [JointFit]) throws -> [CGRect?] {
        let input = context.input, w = input.original.width, h = input.original.height
        // Blur evidence proposes geometric footprints independently of solid-mask
        // residuals. The logical user region is retained; these are internal models.
        var rectangles = blurFootprints(input: input)
        let predictions = [input.original] + (try singleFits.prefix(2).map { try context.render($0.steps) })
        for prediction in predictions {
            try Task.checkCancellation()
            let maps = try TiledFeatureExtractor.extract(prediction, input.observed)
            var values = [Float](repeating: 0, count: w * h)
            var sum: Double = 0, squares: Double = 0, count: Double = 0
            for i in values.indices where context.support[i] {
                if i % 4096 == 0 { try Task.checkCancellation() }
                let value = 0.5 * maps.pixel[i] + 0.2 * maps.edge[i] + 0.3 * maps.structural[i]
                let offset = i * 4
                let unchanged = (0..<4).allSatisfy { prediction.rgba[offset + $0] == input.observed.rgba[offset + $0] }
                let includedValue = input.smallDifferencePolicy == .include && unchanged ? 0 : value
                values[i] = includedValue; sum += Double(includedValue); squares += Double(includedValue * includedValue); count += 1
            }
            let mean = sum / max(1, count)
            let deviation = sqrt(max(0, squares / max(1, count) - mean * mean))
            var settings = RegionConfiguration()
            settings.threshold = input.smallDifferencePolicy == .include ? 0 : Float(min(0.9, max(0.04, mean + deviation)))
            settings.minimumArea = input.smallDifferencePolicy == .include ? 1 : 16
            let components: [DetectedRegion]
            do {
                components = try RegionExtractor.extract(DifferenceMap(width: w, height: h, values: values),
                    sourceSize: PixelSize(width: w, height: h), configuration: settings)
            } catch DifferenceError.tooManyRegions { continue }
            for region in components.sorted(by: { $0.changedPixelCount > $1.changedPixelCount }).prefix(3) {
                let r = region.pixelBounds
                let normalized = CGRect(x: r.minX / CGFloat(w), y: r.minY / CGFloat(h), width: r.width / CGFloat(w), height: r.height / CGFloat(h))
                guard normalized.width * normalized.height < 0.95 else { continue }
                if !rectangles.contains(where: { overlap($0, normalized) > 0.85 }) { rectangles.append(normalized) }
            }
        }
        return [nil] + rectangles.prefix(max(0, context.configuration.maximumFootprints - 1)).map(Optional.some)
    }

    private static func blurFootprints(input: DetectorInput) -> [CGRect] {
        guard let samples = input.blurProfile?.samples, !samples.isEmpty else { return [] }
        let columns = min(6, max(1, input.original.width / 16))
        let rows = min(6, max(1, input.original.height / 16))
        let sorted = samples.sorted { $0.radius < $1.radius }
        var groups = [samples]
        if sorted.count >= 4 {
            let gaps = (1..<sorted.count).map { ($0, sorted[$0].radius - sorted[$0 - 1].radius) }
            if let gap = gaps.max(by: { $0.1 < $1.1 }), gap.1 > 2 {
                groups += [Array(sorted.prefix(gap.0)), Array(sorted.dropFirst(gap.0))]
            }
        }
        var rectangles = [CGRect]()
        for group in groups where group.count >= 2 {
            let halfX = 0.5 / CGFloat(columns), halfY = 0.5 / CGFloat(rows)
            let left = max(0, CGFloat(group.map(\.x).min()!) - halfX)
            let top = max(0, CGFloat(group.map(\.y).min()!) - halfY)
            let right = min(1, CGFloat(group.map(\.x).max()!) + halfX)
            let bottom = min(1, CGFloat(group.map(\.y).max()!) + halfY)
            let rect = CGRect(x: left, y: top, width: right - left, height: bottom - top)
            if rect.width * rect.height < 0.95 && !rectangles.contains(rect) { rectangles.append(rect) }
        }
        return rectangles
    }

    private static func overlap(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let intersection = a.intersection(b)
        let area = intersection.isNull ? 0 : intersection.width * intersection.height
        return area / max(0.000001, a.width * a.height + b.width * b.height - area)
    }

    /// A regression-conditioned proposal using the rendered prefix. For non-final
    /// layers it is only a proposal; later effects can invalidate the regression.
    /// The optimizer accepts it only after re-rendering/scoring the entire chain.
    static func overlayProposal(prefix: AnalysisRaster, input: DetectorInput, support: [Bool],
                                footprint: CGRect?, solid: Bool, limits: ClosedRange<Float>) throws -> EffectParameters? {
        if !solid {
            return try AlphaMaskEstimator.estimate(original: prefix, actual: input.observed,
                support: support, limits: limits, footprint: footprint)?.parameters
        }
        let w = input.original.width, h = input.original.height
        var ma = [Double](repeating: 0, count: 3), mb = ma, aa = 0.0, ab = 0.0, count = 0.0
        for y in 0..<h {
            if y % 16 == 0 { try Task.checkCancellation() }
            for x in 0..<w {
            let i = y * w + x
            guard support[i], footprint?.contains(CGPoint(x: (CGFloat(x) + 0.5) / CGFloat(w), y: (CGFloat(y) + 0.5) / CGFloat(h))) ?? true else { continue }
            count += 1
            for c in 0..<3 {
                let a = Double(prefix.rgba[i * 4 + c]) / 255, b = Double(input.observed.rgba[i * 4 + c]) / 255
                ma[c] += a; mb[c] += b; aa += a * a; ab += a * b
            }
        } }
        guard count >= 16 else { return nil }
        let meanA = ma.map { $0 / count }, meanB = mb.map { $0 / count }
        let variance = aa - ma.enumerated().reduce(0.0) { $0 + $1.element * meanA[$1.offset] }
        let covariance = ab - ma.enumerated().reduce(0.0) { $0 + $1.element * meanB[$1.offset] }
        let alpha: Float = solid ? 1 : min(limits.upperBound, max(limits.lowerBound, Float(1 - covariance / max(0.000001, variance))))
        let colors = (0..<3).map { c in min(1, max(0, (Float(meanB[c]) - (1 - alpha) * Float(meanA[c])) / alpha)) }
        let color = EffectColor(red: colors[0], green: colors[1], blue: colors[2])
        return solid ? .solid(color: color) : .alpha(color: color, opacity: alpha)
    }
}
