import Foundation

enum ColorEstimator {
    /// Shared alpha is fixed; solve each encoded-sRGB overlay color channel.
    /// Mean is the least-squares solution; histogram median is a robust L1 seed.
    static func seeds(input: DetectorInput, alpha: Float) throws -> [EffectColor] {
        guard alpha.isFinite, alpha > 0, alpha <= 1 else { throw DifferenceError.invalidRaster }
        var sums = [Double](repeating: 0, count: 3)
        var histograms = [[Int]](repeating: [Int](repeating: 0, count: 1024), count: 3)
        var count = 0
        for i in input.support.indices where input.support[i] {
            if i % 4096 == 0 { try Task.checkCancellation() }
            count += 1
            for c in 0..<3 {
                let a = Float(input.original.rgba[i * 4 + c]) / 255
                let b = Float(input.processed.rgba[i * 4 + c]) / 255
                let value = (b - (1 - alpha) * a) / alpha
                sums[c] += Double(value)
                let bucket = Int((min(1, max(0, value)) * 1023).rounded())
                histograms[c][bucket] += 1
            }
        }
        guard count > 0 else { return [] }
        let means = sums.map { Float($0 / Double(count)) }
        let medians: [Float] = histograms.map { histogram in
            var cumulative = 0
            for index in histogram.indices {
                cumulative += histogram[index]
                if cumulative >= (count + 1) / 2 { return Float(index) / 1023 }
            }
            return 0
        }
        var result = [EffectColor]()
        for values in [means, medians] {
            let color = EffectColor(red: min(1, max(0, values[0])),
                green: min(1, max(0, values[1])), blue: min(1, max(0, values[2])))
            if !result.contains(color) { result.append(color) }
        }
        return result
    }

    static func leastSquares(input: DetectorInput, alpha: Float) -> EffectColor {
        let a = input.originalFeatures.mean, b = input.processedFeatures.mean
        let values = (0..<3).map { min(1, max(0, (b[$0] - (1 - alpha) * a[$0]) / alpha)) }
        return EffectColor(red: values[0], green: values[1], blue: values[2])
    }
}
