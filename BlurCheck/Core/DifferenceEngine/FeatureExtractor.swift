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

    static func edges(_ gray: [Float], width: Int, height: Int) -> [Float] {
        var result = [Float](repeating: 0, count: gray.count)
        func at(_ x: Int, _ y: Int) -> Float {
            gray[max(0, min(height - 1, y)) * width + max(0, min(width - 1, x))]
        }
        for y in 0..<height {
            for x in 0..<width {
                let gx = -at(x - 1, y - 1) + at(x + 1, y - 1) - 2 * at(x - 1, y) + 2 * at(x + 1, y) - at(x - 1, y + 1) + at(x + 1, y + 1)
                let gy = -at(x - 1, y - 1) - 2 * at(x, y - 1) - at(x + 1, y - 1) + at(x - 1, y + 1) + 2 * at(x, y + 1) + at(x + 1, y + 1)
                result[y * width + x] = min(1, sqrt(gx * gx + gy * gy) / 4)
            }
        }
        return result
    }

    /// Uniform 7x7 local SSIM with truncated border windows and standard L=1 constants.
    /// Integral moments make the window calculation O(number of pixels).
    static func structural(_ a: [Float], _ b: [Float], width: Int, height: Int) throws -> [Float] {
        let stride = width + 1, count = (width + 1) * (height + 1)
        var sa = [Double](repeating: 0, count: count), sb = sa, saa = sa, sbb = sa, sab = sa
        for y in 0..<height {
            if y % 32 == 0 { try Task.checkCancellation() }
            var ra = 0.0, rb = 0.0, raa = 0.0, rbb = 0.0, rab = 0.0
            for x in 0..<width {
                let av = Double(a[y * width + x]), bv = Double(b[y * width + x])
                ra += av; rb += bv; raa += av * av; rbb += bv * bv; rab += av * bv
                let i = (y + 1) * stride + x + 1, above = y * stride + x + 1
                sa[i] = sa[above] + ra; sb[i] = sb[above] + rb
                saa[i] = saa[above] + raa; sbb[i] = sbb[above] + rbb; sab[i] = sab[above] + rab
            }
        }
        var output = [Float](repeating: 0, count: a.count)
        for y in 0..<height {
            if y % 32 == 0 { try Task.checkCancellation() }
            for x in 0..<width {
                let x0 = max(0, x - 3), x1 = min(width, x + 4)
                let y0 = max(0, y - 3), y1 = min(height, y + 4)
                let n = Double((x1 - x0) * (y1 - y0))
                func mean(_ s: [Double]) -> Double {
                    (s[y1 * stride + x1] - s[y0 * stride + x1] - s[y1 * stride + x0] + s[y0 * stride + x0]) / n
                }
                let ma = mean(sa), mb = mean(sb)
                let va = max(0, mean(saa) - ma * ma), vb = max(0, mean(sbb) - mb * mb)
                let covariance = mean(sab) - ma * mb
                let ssim = ((2 * ma * mb + 0.0001) * (2 * covariance + 0.0009)) /
                    ((ma * ma + mb * mb + 0.0001) * (va + vb + 0.0009))
                output[y * width + x] = Float(min(1, max(0, (1 - ssim) / 2)))
            }
        }
        return output
    }
}
