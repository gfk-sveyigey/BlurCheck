import Foundation
import CoreGraphics

struct LocalBlurEstimate: Sendable {
    let x: Float
    let y: Float
    let radius: Float
    let weight: Float
    let error: Float
}

/// Paired-image variable projection: at each Gaussian scale solve shared RGB
/// transmission + channel intercepts, then compare robust color/gradient residuals.
/// Photometric nuisance parameters propose radii only; final candidates must
/// reconstruct without silently applying any fitted color correction.
struct BlurScaleProfile: Sendable {
    let samples: [LocalBlurEstimate]
    let uniformRadii: [Float]
    let evaluatedScales: Int

    static func estimate(input: DetectorInput, limits: ClosedRange<Float>) throws -> BlurScaleProfile {
        let w = input.original.width, h = input.original.height
        let columns = min(6, max(1, w / 16)), rows = min(6, max(1, h / 16))
        var points = [[Int]]()
        for row in 0..<rows { for column in 0..<columns {
            var indices = [Int]()
            let x0 = column * w / columns, x1 = (column + 1) * w / columns
            let y0 = row * h / rows, y1 = (row + 1) * h / rows
            let strideX = max(1, (x1 - x0) / 10), strideY = max(1, (y1 - y0) / 10)
            for y in stride(from: max(1, y0), to: min(h - 1, y1), by: strideY) {
                for x in stride(from: max(1, x0), to: min(w - 1, x1), by: strideX) {
                    let i = y * w + x
                    if input.support[i] && input.support[i + 1] && input.support[i + w] { indices.append(i) }
                }
            }
            points.append(indices)
        } }
        let scales = Array(Set(([Float(0), 0.25, 0.5, 1, 2, 3, 4, 6, 8, 12, 16, 24, 32, 48, 64, limits.upperBound])
            .filter { $0 == 0 || limits.contains($0) })).sorted()
        var profiles = [[Fit?]](repeating: [], count: points.count)
        var global = [(Float, Float)]()
        for radius in scales {
            try Task.checkCancellation()
            let rendered = radius == 0 ? input.original : try EffectRenderer.render(source: input.originalImage,
                bounds: input.region.bounds, parameters: .gaussian(radius: radius))
            var total: Float = 0, count: Float = 0
            for index in points.indices {
                let fit = fit(rendered, input.observed, indices: points[index])
                profiles[index].append(fit)
                if let fit { total += fit.loss; count += 1 }
            }
            if count > 0 { global.append((radius, total / count)) }
        }
        var samples = [LocalBlurEstimate]()
        for index in points.indices {
            let profile = profiles[index]
            guard points[index].count >= 16,
                  let best = profile.indices.filter({ profile[$0] != nil }).min(by: { profile[$0]!.loss < profile[$1]!.loss }),
                  let fit = profile[best], let sharp = profile[0],
                  scales[best] > 0, fit.gain > 0.08, sharp.loss > fit.loss * 1.10,
                  fit.variance > 0.00002 else { continue }
            // Quadratic interpolation of the sampled loss curve in log radius.
            // This is a search proposal, never an unevaluated reported parameter.
            var radius = scales[best]
            if best > 1, best + 1 < scales.count, let left = profile[best - 1], let right = profile[best + 1] {
                let a = log(scales[best - 1]), b = log(scales[best]), c = log(scales[best + 1])
                let slope0 = (fit.loss - left.loss) / (b - a), slope1 = (right.loss - fit.loss) / (c - b)
                let curvature = (slope1 - slope0) / (c - a)
                if curvature > 0 {
                    radius = exp(min(c, max(a, (a + b - slope0 / curvature) / 2)))
                }
            }
            let row = index / columns, column = index % columns
            samples.append(LocalBlurEstimate(x: (Float(column) + 0.5) / Float(columns),
                y: (Float(row) + 0.5) / Float(rows), radius: radius,
                weight: min(1, max(0, 1 - fit.loss / max(0.000001, sharp.loss))), error: fit.loss))
        }
        return BlurScaleProfile(samples: samples,
            uniformRadii: global.sorted { $0.1 < $1.1 }.filter { $0.0 > 0 }.prefix(3).map(\.0), evaluatedScales: scales.count)
    }

    private struct Fit { let loss: Float; let gain: Float; let variance: Float }
    private static func fit(_ a: AnalysisRaster, _ b: AnalysisRaster, indices: [Int]) -> Fit? {
        guard indices.count >= 16 else { return nil }
        var weights = [Double](repeating: 1, count: indices.count)
        var gain = 1.0, offset = [Double](repeating: 0, count: 3), variance = 0.0
        for _ in 0..<3 {
            var ma = [Double](repeating: 0, count: 3), mb = ma, xx = 0.0, xy = 0.0, n = 0.0
            for (j, i) in indices.enumerated() {
                let weight = weights[j]; n += weight
                for c in 0..<3 {
                    let x = Double(a.rgba[i * 4 + c]) / 255, y = Double(b.rgba[i * 4 + c]) / 255
                    ma[c] += weight * x; mb[c] += weight * y
                    xx += weight * x * x; xy += weight * x * y
                }
            }
            guard n > 0 else { return nil }
            variance = xx - (0..<3).reduce(0.0) { $0 + ma[$1] * ma[$1] / n }
            guard variance / (3 * n) > 0.00002 else { return nil }
            let covariance = xy - (0..<3).reduce(0.0) { $0 + ma[$1] * mb[$1] / n }
            gain = min(1.5, max(0, covariance / variance))
            offset = (0..<3).map { (mb[$0] - gain * ma[$0]) / n }
            for (j, i) in indices.enumerated() {
                var error = 0.0
                for c in 0..<3 { error += abs(gain * Double(a.rgba[i * 4 + c]) / 255 + offset[c] - Double(b.rgba[i * 4 + c]) / 255) / 3 }
                weights[j] = min(1, 0.025 / max(0.000001, error))
            }
        }
        var loss = 0.0
        func huber(_ value: Double) -> Double {
            let v = abs(value), delta = 0.025
            return v <= delta ? v * v / (2 * delta) : v - delta / 2
        }
        for i in indices {
            for c in 0..<3 {
                let x = Double(a.rgba[i * 4 + c]) / 255, y = Double(b.rgba[i * 4 + c]) / 255
                loss += huber(gain * x + offset[c] - y) / 3
                for neighbor in [i + 1, i + a.width] {
                    let dx = Double(a.rgba[neighbor * 4 + c]) / 255 - x
                    let dy = Double(b.rgba[neighbor * 4 + c]) / 255 - y
                    loss += 0.25 * huber(gain * dx - dy) / 3
                }
            }
        }
        return Fit(loss: Float(loss / Double(indices.count)), gain: Float(gain), variance: Float(variance / Double(indices.count * 3)))
    }
}
