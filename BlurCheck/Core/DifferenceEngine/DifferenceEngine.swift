import Foundation
import CoreGraphics

struct DifferenceConfiguration: Sendable {
    var scaleCount = 3
    var regions = RegionConfiguration()
    var smallDifferencePolicy = SmallDifferencePolicy.ignore

    var effectiveRegions: RegionConfiguration {
        guard smallDifferencePolicy == .include else { return regions }
        var settings = regions
        settings.threshold = 0; settings.minimumArea = 1
        return settings
    }
}

enum DifferenceEngine {
    static func analyze(original: CGImage, processed: CGImage,
                        selections: [ManualSelection] = [],
                        configuration: DifferenceConfiguration = DifferenceConfiguration()) throws -> DifferenceResult {
        guard original.width == processed.width, original.height == processed.height else { throw DifferenceError.sizeMismatch }
        try Task.checkCancellation()
        try AnalysisMemoryBudget.device.validate(width: original.width, height: original.height)
        let a = try AnalysisRaster(image: original)
        let b = try AnalysisRaster(image: processed)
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
        try Task.checkCancellation()
        try AnalysisMemoryBudget.device.validate(width: original.width, height: original.height)
        let w = original.width, h = original.height
        var a = original, b = processed
        var pixel = [Float](), edge = [Float](), structural = [Float]()
        var combined = [Float](repeating: 0, count: w * h)
        var totalWeight: Float = 0
        for level in 0..<configuration.scaleCount {
            try Task.checkCancellation()
            let features = try TiledFeatureExtractor.extract(a, b)
            let p = features.pixel, e = features.edge, s = features.structural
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
            if y % 16 == 0 { try Task.checkCancellation() }
            for x in 0..<w {
                let i = y * w + x
                combined[i] /= totalWeight
                // Do not turn SSIM floating-point drift or scale halos on exactly
                // equal decoded pixels into "micro changes" in inclusion mode.
                if configuration.smallDifferencePolicy == .include {
                    let offset = i * 4
                    if (0..<4).allSatisfy({ original.rgba[offset + $0] == processed.rgba[offset + $0] }) {
                        combined[i] = 0
                    }
                }
                if !selections.isEmpty {
                    let point = CGPoint(x: (Double(x) + 0.5) / Double(w), y: (Double(y) + 0.5) / Double(h))
                    if !selections.contains(where: { $0.containsValidated(point) }) {
                        combined[i] = 0; pixel[i] = 0; edge[i] = 0; structural[i] = 0
                    }
                }
            }
        }
        let size = sourceSize ?? PixelSize(width: w, height: h)
        let map = DifferenceMap(width: w, height: h, values: combined)
        let regions = try RegionPartitioner.regions(map: map, sourceSize: size, selections: selections, configuration: configuration.effectiveRegions)
        return DifferenceResult(sourceSize: size,
            pixel: DifferenceMap(width: w, height: h, values: pixel),
            edge: DifferenceMap(width: w, height: h, values: edge),
            structural: DifferenceMap(width: w, height: h, values: structural), combined: map,
            regions: regions, heatmap: try HeatmapRenderer.render(map), smallDifferencePolicy: configuration.smallDifferencePolicy)
    }
}
