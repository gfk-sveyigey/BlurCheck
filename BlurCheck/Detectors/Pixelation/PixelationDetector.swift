import Foundation

struct PixelationDetector: EffectDetector {
    let kind = EffectKind.pixelation
    var configuration = ReverseSearchConfiguration()

    private struct Grid {
        let size: Int, x: Int, y: Int
        let contrast: Float
    }

    func candidates(for input: DetectorInput) throws -> [EffectCandidate] {
        guard configuration.isValid else { throw DifferenceError.invalidRaster }
        let w = input.processed.width, h = input.processed.height
        guard w >= 8, h >= 8, input.originalFeatures.variance > 0.00005 else { return [] }
        var vertical = [Float](repeating: 0, count: w), horizontal = [Float](repeating: 0, count: h)
        var vc = [Int](repeating: 0, count: w), hc = [Int](repeating: 0, count: h)
        for y in 0..<h {
            if y % 32 == 0 { try Task.checkCancellation() }
            for x in 0..<w {
                let i = y * w + x
                guard input.support[i] else { continue }
                for c in 0..<3 {
                    let value = Float(input.processed.rgba[i * 4 + c]) / 255
                    if x > 0 && input.support[i - 1] {
                        vertical[x] += abs(value - Float(input.processed.rgba[(i - 1) * 4 + c]) / 255) / 3
                        if c == 0 { vc[x] += 1 }
                    }
                    if y > 0 && input.support[i - w] {
                        horizontal[y] += abs(value - Float(input.processed.rgba[(i - w) * 4 + c]) / 255) / 3
                        if c == 0 { hc[y] += 1 }
                    }
                }
            }
        }
        for x in 0..<w where vc[x] > 0 { vertical[x] /= Float(vc[x]) }
        for y in 0..<h where hc[y] > 0 { horizontal[y] /= Float(hc[y]) }
        let originX = Int(input.region.bounds.minX), originY = Int(input.region.bounds.minY)
        func offsets(_ values: [Float], counts: [Int], size: Int, origin: Int) -> [(Int, Float)] {
            var result = [(Int, Float)]()
            for offset in 0..<size {
                var boundary: Float = 0, interior: Float = 0, nb: Float = 0, ni: Float = 0
                for index in 1..<values.count where counts[index] > 0 {
                    if (index + origin - offset) % size == 0 { boundary += values[index]; nb += 1 }
                    else { interior += values[index]; ni += 1 }
                }
                // At least two grid lines are needed to support periodicity.
                guard nb >= 2, ni > 0 else { continue }
                let b = boundary / nb, inside = interior / ni
                result.append((offset, (b - inside) / max(0.0001, b + inside)))
            }
            return Array(result.sorted { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 > $1.1 }.prefix(2))
        }
        var grids = [Grid]()
        for size in configuration.pixelationBlocks {
            try Task.checkCancellation()
            let xs = offsets(vertical, counts: vc, size: size, origin: originX)
            let ys = offsets(horizontal, counts: hc, size: size, origin: originY)
            for x in xs { for y in ys { grids.append(Grid(size: size, x: x.0, y: y.0, contrast: min(x.1, y.1))) } }
        }
        grids.sort {
            if $0.contrast != $1.contrast { return $0.contrast > $1.contrast }
            if $0.size != $1.size { return $0.size < $1.size }
            return ($0.x, $0.y) < ($1.x, $1.y)
        }
        // Keep different block sizes so a strong harmonic cannot consume the whole shortlist.
        var shortlisted = [Grid](), perSize = [Int: Int]()
        for grid in grids where grid.contrast > 0 {
            if perSize[grid.size, default: 0] >= 2 { continue }
            shortlisted.append(grid); perSize[grid.size, default: 0] += 1
            if shortlisted.count == 16 { break }
        }
        var candidates = [EffectCandidate]()
        for grid in shortlisted {
            let evidence = [String(format: "横纵网格边界与块内差异对比 %.4f", grid.contrast),
                "检测二维周期边界，使用原图块均值模型和完整网格邻域模拟。",
                "仅支持方形、轴对齐、整数块网格；中心采样等其他像素化算法可能返回 Unknown。"]
            let compatible = grid.contrast > 0.20 && input.processedFeatures.variance < input.originalFeatures.variance * 1.05
            candidates.append(try input.evaluate(.pixelation(blockSize: grid.size, offsetX: grid.x, offsetY: grid.y),
                evidence: evidence, modelEvidence: compatible))
        }
        candidates.sort { $0.residuals.combined < $1.residuals.combined }
        guard let best = candidates.first else { return [] }
        let trace = OptimizationTrace(initialError: best.residuals.combined, finalError: best.residuals.combined,
            evaluations: candidates.count, searchDescription: "块大小 \(configuration.pixelationBlocks)；二维网格偏移筛选，最多 16 个模型重建比较。",
            atSearchBoundary: false, nearOptimalRange: nil)
        return Array(candidates.prefix(3)).enumerated().map { $0.element.withOptimization($0.offset == 0 ? trace : nil) }
    }
}
