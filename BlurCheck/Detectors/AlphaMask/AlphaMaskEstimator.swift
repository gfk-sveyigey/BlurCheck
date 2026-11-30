import Foundation
import CoreGraphics

struct AlphaMaskEstimate {
    let parameters: EffectParameters
    let robustError: Float
    let inlierFraction: Float
    let transmission: Float
    let sourceVariance: Float
    let sampleCount: Int
}

/// Variable projection: for fixed alpha solve bounded premultiplied RGB overlay
/// with Huber IRLS, then search alpha. Never clip an impossible unconstrained
/// color after fitting; the physical constraint is inside each objective.
enum AlphaMaskEstimator {
    static func estimate(original: AnalysisRaster, actual: AnalysisRaster, support: [Bool],
                         limits: ClosedRange<Float>, footprint: CGRect? = nil) throws -> AlphaMaskEstimate? {
        guard original.width == actual.width, original.height == actual.height,
              support.count == original.width * original.height else { throw DifferenceError.invalidRaster }
        let w = original.width, h = original.height
        let columns = min(w, max(1, Int(sqrt(8192 * Double(w) / Double(h)))))
        let rows = min(h, max(1, 8192 / columns))
        var indices = [Int]()
        for row in 0..<rows {
            try Task.checkCancellation()
            let y = min(h - 1, Int((Double(row) + 0.5) * Double(h) / Double(rows)))
            for column in 0..<columns {
                let x = min(w - 1, Int((Double(column) + 0.5) * Double(w) / Double(columns)))
                let i = y * w + x
                if support[i], footprint?.contains(CGPoint(x: (CGFloat(x) + 0.5) / CGFloat(w), y: (CGFloat(y) + 0.5) / CGFloat(h))) ?? true { indices.append(i) }
            }
        }
        guard indices.count >= 16 else { return nil }
        var variance: Float = 0
        for c in 0..<3 {
            var sum: Double = 0, squares: Double = 0
            for i in indices { let v = Double(original.rgba[i * 4 + c]) / 255; sum += v; squares += v * v }
            let n = Double(indices.count)
            variance += Float(max(0, squares / n - sum * sum / (n * n))) / 3
        }
        guard variance > 0.00005 else { return nil }
        func evaluate(_ alpha: Float) throws -> AlphaMaskEstimate {
            try Task.checkCancellation()
            let transmission = 1 - alpha
            var colors = [Float]()
            for c in 0..<3 {
                let offsets = indices.map { (Float(actual.rgba[$0 * 4 + c]) - transmission * Float(original.rgba[$0 * 4 + c])) / 255 }
                var intercept = min(alpha, max(0, offsets.reduce(0, +) / Float(offsets.count)))
                for _ in 0..<5 {
                    var weighted: Float = 0, total: Float = 0
                    for offset in offsets {
                        let weight = min(1, 0.015 / max(0.000001, abs(offset - intercept)))
                        weighted += weight * offset; total += weight
                    }
                    intercept = min(alpha, max(0, weighted / max(0.000001, total)))
                }
                colors.append(intercept / alpha)
            }
            var loss: Float = 0, inliers = 0
            for i in indices {
                var error: Float = 0
                for c in 0..<3 {
                    let residual = abs(transmission * Float(original.rgba[i * 4 + c]) / 255 + alpha * colors[c] - Float(actual.rgba[i * 4 + c]) / 255)
                    loss += (residual <= 0.015 ? residual * residual / 0.03 : residual - 0.0075) / 3
                    error += residual / 3
                }
                if error <= 0.03 { inliers += 1 }
            }
            return AlphaMaskEstimate(parameters: .alpha(color: EffectColor(red: colors[0], green: colors[1], blue: colors[2]), opacity: alpha),
                robustError: loss / Float(indices.count), inlierFraction: Float(inliers) / Float(indices.count),
                transmission: transmission, sourceVariance: variance, sampleCount: indices.count)
        }
        let grid = (0...16).map { limits.lowerBound + Float($0) / 16 * (limits.upperBound - limits.lowerBound) }
        var evaluated = [AlphaMaskEstimate]()
        for alpha in grid { evaluated.append(try evaluate(alpha)) }
        let index = evaluated.indices.min { evaluated[$0].robustError < evaluated[$1].robustError }!
        var low = grid[max(0, index - 1)], high = grid[min(16, index + 1)]
        var best = evaluated[index]
        for _ in 0..<12 {
            let a = low + (high - low) / 3, b = high - (high - low) / 3
            let first = try evaluate(a), second = try evaluate(b)
            if first.robustError < best.robustError { best = first }
            if second.robustError < best.robustError { best = second }
            if first.robustError < second.robustError { high = b } else { low = a }
        }
        return best
    }
}
