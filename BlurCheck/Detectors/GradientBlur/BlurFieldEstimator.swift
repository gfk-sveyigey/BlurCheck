import Foundation

/// Fit a two-endpoint radius field to independently estimated local blur scales.
/// Insufficient coverage / constant fields produce no gradient proposal.
enum BlurFieldEstimator {
    static func proposals(profile: BlurScaleProfile, width: Int, height: Int, maximum: Float) -> [GradientBlurParameters] {
        guard profile.samples.count >= 4 else { return [] }
        var fits = [(GradientBlurParameters, Float)]()
        // Unlike a fixed blur-strength guess, these geometries fit both endpoint
        // radii from observed local scales before reconstruction evaluation.
        for geometry in GradientEstimator.initialGeometries {
            for curve in GradientCurve.searchSeeds {
            let coordinate = geometry.prepared(width: width, height: height)
            var s: Float = 0, t: Float = 0, tt: Float = 0, r: Float = 0, tr: Float = 0
            for sample in profile.samples {
                let x = curve.value(at: coordinate.value(x: sample.x, y: sample.y)), weight = sample.weight
                s += weight; t += weight * x; tt += weight * x * x
                r += weight * sample.radius; tr += weight * x * sample.radius
            }
            let determinant = s * tt - t * t
            guard determinant > max(0.00001, s * s * 0.005) else { continue }
            let slope = (s * tr - t * r) / determinant
            let intercept = (r - slope * t) / s
            let start = min(maximum, max(0, intercept)), end = min(maximum, max(0, intercept + slope))
            guard abs(start - end) > 0.5 else { continue }
            let parameters = GradientBlurParameters(geometry: geometry, startRadius: start, endRadius: end, curve: curve)
            var error: Float = 0
            for sample in profile.samples {
                let predicted = parameters.radius(at: coordinate.value(x: sample.x, y: sample.y))
                error += sample.weight * min(abs(predicted - sample.radius), 4)
            }
            fits.append((parameters, error / max(0.00001, s)))
            }
        }
        // Keep different geometry families, rather than spending every evaluation
        // on near-identical linear parameterizations.
        let sorted = fits.sorted { $0.1 < $1.1 }
        var result = [GradientBlurParameters]()
        if let best = sorted.first { result.append(best.0) }
        if let radial = sorted.first(where: { if case .radial = $0.0.geometry { return true }; return false }), !result.contains(radial.0) { result.append(radial.0) }
        if let linear = sorted.first(where: { if case .linear = $0.0.geometry { return true }; return false }), !result.contains(linear.0) { result.append(linear.0) }
        for item in sorted where !result.contains(item.0) {
            if result.count >= 4 { break }; result.append(item.0)
        }
        return result
    }
}
