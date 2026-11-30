import Foundation
import CoreGraphics

struct GradientEstimate {
    let parameters: GradientMaskParameters
    let sampleMAE: Float
    let sampleCount: Int
}

/// For a fixed geometry t, solve P_c = O_c*(1-a0-da*t)+b0_c+db_c*t.
/// There are 8 coupled unknowns: a0, da, and 2 premultiplied-color terms/channel.
/// This is a proposal only: all final candidates are rendered and multi-metric scored.
enum GradientEstimator {
    static var initialGeometries: [GradientGeometry] {
        var result = [GradientGeometry]()
        let spans: [(Float, Float)] = [(0, 1), (0.15, 0.85), (0.3, 0.7)]
        for index in 0..<12 { for span in spans {
            result.append(.linear(angle: Float(index) * .pi / 12, start: span.0, end: span.1))
        } }
        let centers = [CGPoint(x: 0.5, y: 0.5), CGPoint(x: 0.25, y: 0.5), CGPoint(x: 0.75, y: 0.5),
                       CGPoint(x: 0.5, y: 0.25), CGPoint(x: 0.5, y: 0.75)]
        for center in centers { for radius in [Float(0.5), Float(1), Float(2)] { result.append(.radial(center: center, radius: radius)) } }
        return result
    }

    static func estimate(original: AnalysisRaster, actual: AnalysisRaster, support: [Bool], geometry: GradientGeometry,
                         footprint: CGRect? = nil, curve: GradientCurve = GradientCurve()) throws -> GradientEstimate? {
        guard geometry.isValid, curve.isValid, original.width == actual.width, original.height == actual.height,
              support.count == original.width * original.height else { return nil }
        let frame = CGRect(x: 0, y: 0, width: original.width, height: original.height)
        let area = footprint.map { CGRect(x: $0.minX * CGFloat(original.width), y: $0.minY * CGFloat(original.height),
            width: $0.width * CGFloat(original.width), height: $0.height * CGFloat(original.height)).integral.intersection(frame) } ?? frame
        guard !area.isNull, !area.isInfinite, area.width > 0, area.height > 0 else { return nil }
        // Aspect-aware grid, including long thin images: never over 8192 seeds.
        let columns = min(Int(area.width), min(8192, max(1, Int(sqrt(8192 * Double(area.width / area.height))))))
        let rows = min(Int(area.height), max(1, 8192 / columns))
        var matrix = [[Double]](repeating: [Double](repeating: 0, count: 8), count: 8)
        var rhs = [Double](repeating: 0, count: 8)
        var samples = [(Int, Float)](), tSum = 0.0, ttSum = 0.0
        samples.reserveCapacity(columns * rows)
        let coordinate = geometry.prepared(width: Int(area.width), height: Int(area.height))
        let channelIndices = [[0, 1, 2, 3], [0, 1, 4, 5], [0, 1, 6, 7]]
        for row in 0..<rows {
            try Task.checkCancellation()
            let y = Int(area.minY) + min(Int(area.height) - 1, Int((Double(row) + 0.5) * Double(area.height) / Double(rows)))
            for column in 0..<columns {
                let x = Int(area.minX) + min(Int(area.width) - 1, Int((Double(column) + 0.5) * Double(area.width) / Double(columns)))
                let i = y * original.width + x
                guard support[i] else { continue }
                let position = coordinate.value(x: Float((CGFloat(x) - area.minX + 0.5) / area.width), y: Float((CGFloat(y) - area.minY + 0.5) / area.height))
                let t = curve.value(at: position)
                samples.append((i, position)); tSum += Double(t); ttSum += Double(t * t)
                for c in 0..<3 {
                    let source = Double(original.rgba[i * 4 + c]) / 255
                    let target = Double(actual.rgba[i * 4 + c]) / 255 - source
                    let indices = channelIndices[c]
                    func value(_ k: Int) -> Double {
                        switch k { case 0: return -source; case 1: return -source * Double(t); case 2: return 1; default: return Double(t) }
                    }
                    for row in 0..<4 {
                        let vr = value(row)
                        rhs[indices[row]] += vr * target
                        for column in 0..<4 { matrix[indices[row]][indices[column]] += vr * value(column) }
                    }
                }
            }
        }
        guard samples.count >= 64 else { return nil }
        let n = Double(samples.count)
        guard ttSum / n - (tSum / n) * (tSum / n) > 0.005,
              let solution = solve(matrix, rhs) else { return nil }
        let a0 = Float(solution[0]), a1 = Float(solution[0] + solution[1])
        guard a0 >= -0.02, a0 <= 1.02, a1 >= -0.02, a1 <= 1.02 else { return nil }
        let start = min(1, max(0, a0)), end = min(1, max(0, a1))
        var c0 = [Float](), c1 = [Float]()
        for c in 0..<3 {
            let first = start < 0.001 ? 0 : Float(solution[2 + c * 2]) / start
            let last = end < 0.001 ? 0 : Float(solution[2 + c * 2] + solution[3 + c * 2]) / end
            guard first >= -0.04, first <= 1.04, last >= -0.04, last <= 1.04 else { return nil }
            c0.append(min(1, max(0, first))); c1.append(min(1, max(0, last)))
        }
        let parameters = GradientMaskParameters(geometry: geometry,
            startColor: EffectColor(red: c0[0], green: c0[1], blue: c0[2]), endColor: EffectColor(red: c1[0], green: c1[1], blue: c1[2]),
            startOpacity: start, endOpacity: end, curve: curve)
        var error: Double = 0
        for (i, t) in samples { for c in 0..<3 {
            error += Double(abs(parameters.composite(source: Float(original.rgba[i * 4 + c]) / 255, channel: c, position: t) - Float(actual.rgba[i * 4 + c]) / 255)) / (3 * n)
        } }
        return GradientEstimate(parameters: parameters, sampleMAE: Float(error), sampleCount: samples.count)
    }

    private static func solve(_ matrix: [[Double]], _ rhs: [Double]) -> [Double]? {
        var augmented = matrix.enumerated().map { $0.element + [rhs[$0.offset]] }
        let scale = matrix.indices.map { matrix[$0][$0] }.max() ?? 0
        guard scale > 0 else { return nil }
        // No ridge-generated answer for a singular/unidentifiable gradient model.
        for pivot in 0..<8 {
            let row = (pivot..<8).max { abs(augmented[$0][pivot]) < abs(augmented[$1][pivot]) }!
            guard abs(augmented[row][pivot]) > scale * 1e-8 else { return nil }
            if row != pivot { augmented.swapAt(row, pivot) }
            let divisor = augmented[pivot][pivot]
            for column in pivot...8 { augmented[pivot][column] /= divisor }
            for other in 0..<8 where other != pivot {
                let factor = augmented[other][pivot]
                for column in pivot...8 { augmented[other][column] -= factor * augmented[pivot][column] }
            }
        }
        let result = augmented.map { $0[8] }
        return result.allSatisfy(\.isFinite) ? result : nil
    }

    static func nearby(_ geometry: GradientGeometry, scale: Float) -> [GradientGeometry] {
        var result = [GradientGeometry]()
        switch geometry {
        case let .linear(angle, start, end):
            for sign in [Float(-1), Float(1)] {
                result.append(.linear(angle: min(.pi, max(0, angle + sign * .pi / 24 * scale)), start: start, end: end))
                result.append(.linear(angle: angle, start: min(end - 0.01, max(0, start + sign * 0.12 * scale)), end: end))
                result.append(.linear(angle: angle, start: start, end: max(start + 0.01, min(1, end + sign * 0.12 * scale))))
            }
        case let .radial(center, radius):
            for sign in [Float(-1), Float(1)] {
                result.append(.radial(center: CGPoint(x: min(1, max(0, center.x + CGFloat(sign * 0.1 * scale))), y: center.y), radius: radius))
                result.append(.radial(center: CGPoint(x: center.x, y: min(1, max(0, center.y + CGFloat(sign * 0.1 * scale)))), radius: radius))
                result.append(.radial(center: center, radius: min(8, max(0.02, radius + sign * 0.25 * scale))))
            }
        }
        return result.filter(\.isValid)
    }
}
