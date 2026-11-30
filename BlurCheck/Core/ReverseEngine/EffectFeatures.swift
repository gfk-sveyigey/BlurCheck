import Foundation

struct EffectFeatures {
    let mean: [Float]
    let variance: Float
    let meanEdge: Float
    let spectrum: [Float]
    let frequencyPatchCount: Int
    var highFrequency: Float { spectrum.suffix(3).reduce(0, +) }

    static func extract(_ raster: AnalysisRaster, support: [Bool]) throws -> EffectFeatures {
        let gray = try raster.luminanceValues()
        let edges = try FeatureExtractor.edges(gray, width: raster.width, height: raster.height)
        var means = [Double](repeating: 0, count: 3), squares = means
        var count = 0.0, edge = 0.0, edgeCount = 0.0
        for i in support.indices where support[i] {
            if i % 4096 == 0 { try Task.checkCancellation() }
            count += 1
            let x = i % raster.width, y = i / raster.width
            var interior = true
            for ny in max(0, y - 1)...min(raster.height - 1, y + 1) {
                for nx in max(0, x - 1)...min(raster.width - 1, x + 1) {
                    if !support[ny * raster.width + nx] { interior = false }
                }
            }
            if interior { edge += Double(edges[i]); edgeCount += 1 }
            for c in 0..<3 {
                let v = Double(raster.rgba[i * 4 + c]) / 255
                means[c] += v; squares[c] += v * v
            }
        }
        let n = max(1, count)
        let colors = means.map { $0 / n }
        let variance = (0..<3).reduce(0.0) { sum, c in sum + max(0, squares[c] / n - colors[c] * colors[c]) } / 3
        let frequency = try FrequencyFeatures.bands(gray: gray, width: raster.width, height: raster.height, support: support)
        return EffectFeatures(mean: colors.map(Float.init), variance: Float(variance), meanEdge: Float(edge / max(1, edgeCount)),
            spectrum: frequency.bands, frequencyPatchCount: frequency.patchCount)
    }
}
