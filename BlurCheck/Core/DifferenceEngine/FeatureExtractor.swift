import Foundation

/// Local features are computed without UI dependencies. No effect classification.
enum FeatureExtractor {
    static func pixel(_ a: AnalysisRaster, _ b: AnalysisRaster) -> [Float] {
        (0..<(a.width * a.height)).map { i in
            let offset = i * 4
            var color: Float = 0
            for c in 0..<3 { color += abs(Float(a.rgba[offset + c]) - Float(b.rgba[offset + c])) / 765 }
            let alpha = abs(Float(a.rgba[offset + 3]) - Float(b.rgba[offset + 3])) / 255
            return max(color, alpha)
        }
    }

    static func edges(_ gray: [Float], width: Int, height: Int) throws -> [Float] {
        var result = [Float](repeating: 0, count: gray.count)
        func at(_ x: Int, _ y: Int) -> Float {
            gray[max(0, min(height - 1, y)) * width + max(0, min(width - 1, x))]
        }
        for y in 0..<height {
            if y % 16 == 0 { try Task.checkCancellation() }
            for x in 0..<width {
                let gx = -at(x - 1, y - 1) + at(x + 1, y - 1) - 2 * at(x - 1, y) + 2 * at(x + 1, y) - at(x - 1, y + 1) + at(x + 1, y + 1)
                let gy = -at(x - 1, y - 1) - 2 * at(x, y - 1) - at(x + 1, y - 1) + at(x - 1, y + 1) + 2 * at(x, y + 1) + at(x + 1, y + 1)
                result[y * width + x] = min(1, sqrt(gx * gx + gy * gy) / 4)
            }
        }
        return result
    }

    /// Uniform 7x7 SSIM. Sliding column moments use O(width) scratch memory.
    static func structural(_ a: [Float], _ b: [Float], width: Int, height: Int) throws -> [Float] {
        var columns = [[Double]](repeating: [Double](repeating: 0, count: width), count: 5)
        func updateRow(_ y: Int, sign: Double) {
            for x in 0..<width {
                let av = Double(a[y * width + x]), bv = Double(b[y * width + x])
                columns[0][x] += sign * av; columns[1][x] += sign * bv
                columns[2][x] += sign * av * av; columns[3][x] += sign * bv * bv
                columns[4][x] += sign * av * bv
            }
        }
        for y in 0..<min(height, 4) { updateRow(y, sign: 1) }
        var output = [Float](repeating: 0, count: a.count)
        for y in 0..<height {
            if y % 16 == 0 { try Task.checkCancellation() }
            if y > 0 {
                if y - 4 >= 0 { updateRow(y - 4, sign: -1) }
                if y + 3 < height { updateRow(y + 3, sign: 1) }
            }
            var sums = [Double](repeating: 0, count: 5)
            for x in 0..<min(width, 4) { for m in 0..<5 { sums[m] += columns[m][x] } }
            for x in 0..<width {
                if x > 0 {
                    for m in 0..<5 {
                        if x - 4 >= 0 { sums[m] -= columns[m][x - 4] }
                        if x + 3 < width { sums[m] += columns[m][x + 3] }
                    }
                }
                let n = Double((min(width, x + 4) - max(0, x - 3)) * (min(height, y + 4) - max(0, y - 3)))
                let ma = sums[0] / n, mb = sums[1] / n
                let va = max(0, sums[2] / n - ma * ma), vb = max(0, sums[3] / n - mb * mb)
                let covariance = sums[4] / n - ma * mb
                let ssim = ((2 * ma * mb + 0.0001) * (2 * covariance + 0.0009)) /
                    ((ma * ma + mb * mb + 0.0001) * (va + vb + 0.0009))
                output[y * width + x] = Float(min(1, max(0, (1 - ssim) / 2)))
            }
        }
        return output
    }
}
