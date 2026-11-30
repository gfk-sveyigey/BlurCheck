import Foundation
import CoreGraphics

struct DifferenceConfiguration: Sendable {
    var maximumDimension = 1024
    var scaleCount = 3
    var regions = RegionConfiguration()
}

enum DifferenceEngine {
    static func analyze(original: CGImage, processed: CGImage,
                        selections: [ManualSelection] = [],
                        configuration: DifferenceConfiguration = DifferenceConfiguration()) throws -> DifferenceResult {
        guard original.width == processed.width, original.height == processed.height else { throw DifferenceError.sizeMismatch }
        let a = try AnalysisRaster(image: original, maximumDimension: configuration.maximumDimension)
        let b = try AnalysisRaster(image: processed, maximumDimension: configuration.maximumDimension)
        return try analyze(original: a, processed: b,
            sourceSize: PixelSize(width: original.width, height: original.height),
            selections: selections, configuration: configuration)
    }

    static func analyze(original: AnalysisRaster, processed: AnalysisRaster, sourceSize: PixelSize? = nil,
                        selections: [ManualSelection] = [],
                        configuration: DifferenceConfiguration = DifferenceConfiguration()) throws -> DifferenceResult {
        guard original.width == processed.width, original.height == processed.height else { throw DifferenceError.sizeMismatch }
        guard (1...4).contains(configuration.scaleCount), sourceSize == nil || (sourceSize!.width > 0 && sourceSize!.height > 0) else {
            throw DifferenceError.invalidRaster
        }
        guard selections.allSatisfy(\.isValid) else { throw DifferenceError.invalidSelection }
        let w = original.width, h = original.height
        var a = original, b = processed
        var pixel = [Float](), edge = [Float](), structural = [Float]()
        var combined = [Float](repeating: 0, count: w * h)
        var totalWeight: Float = 0
        for level in 0..<configuration.scaleCount {
            try Task.checkCancellation()
            let p = FeatureExtractor.pixel(a, b)
            let la = a.luminance, lb = b.luminance
            let ea = FeatureExtractor.edges(la, width: a.width, height: a.height)
            let eb = FeatureExtractor.edges(lb, width: b.width, height: b.height)
            let e = zip(ea, eb).map { abs($0 - $1) }
            let s = try FeatureExtractor.structural(la, lb, width: a.width, height: a.height)
            if level == 0 { pixel = p; edge = e; structural = s }
            let weight = 1 / Float(1 << level)
            totalWeight += weight
            for y in 0..<h {
                if y % 32 == 0 { try Task.checkCancellation() }
                for x in 0..<w {
                    let index = min(a.height - 1, y * a.height / h) * a.width + min(a.width - 1, x * a.width / w)
                    combined[y * w + x] += weight * (0.5 * p[index] + 0.2 * e[index] + 0.3 * s[index])
                }
            }
            if level + 1 < configuration.scaleCount { a = try a.reduced(); b = try b.reduced() }
        }
        for y in 0..<h {
            for x in 0..<w {
                let i = y * w + x
                combined[i] /= totalWeight
                if !selections.isEmpty {
                    let point = CGPoint(x: (Double(x) + 0.5) / Double(w), y: (Double(y) + 0.5) / Double(h))
                    if !selections.contains(where: { $0.contains(point) }) {
                        combined[i] = 0; pixel[i] = 0; edge[i] = 0; structural[i] = 0
                    }
                }
            }
        }
        let size = sourceSize ?? PixelSize(width: w, height: h)
        let map = DifferenceMap(width: w, height: h, values: combined)
        let regions = try RegionExtractor.extract(map, sourceSize: size, configuration: configuration.regions)
        return DifferenceResult(sourceSize: size,
            pixel: DifferenceMap(width: w, height: h, values: pixel),
            edge: DifferenceMap(width: w, height: h, values: edge),
            structural: DifferenceMap(width: w, height: h, values: structural), combined: map,
            regions: regions, heatmap: try HeatmapRenderer.render(map))
    }
}
