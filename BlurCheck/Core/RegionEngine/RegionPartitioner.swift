import Foundation
import CoreGraphics

/// Changes locate candidate subregions only; they never identify an effect.
/// A manual whole-region instruction takes precedence over connected components.
enum RegionPartitioner {
    static func regions(map: DifferenceMap, sourceSize: PixelSize, selections: [ManualSelection],
                        configuration: RegionConfiguration = RegionConfiguration()) throws -> [DetectedRegion] {
        guard map.width > 0, map.height > 0, map.width <= Int.max / map.height / 4,
              map.values.count == map.width * map.height, sourceSize.width > 0, sourceSize.height > 0,
              configuration.threshold.isFinite, configuration.threshold >= 0, configuration.threshold <= 1,
              configuration.minimumArea > 0, configuration.mergeGap >= 0,
              selections.allSatisfy(\.isValid) else { throw DifferenceError.invalidSelection }
        guard !selections.isEmpty else {
            return try RegionExtractor.extract(map, sourceSize: sourceSize, configuration: configuration)
        }
        var output = [DetectedRegion]()
        for selection in selections {
            try Task.checkCancellation()
            let xs = selection.vertices.map(\.x), ys = selection.vertices.map(\.y)
            let x0 = max(0, Int(floor(xs.min()! * CGFloat(map.width))))
            let y0 = max(0, Int(floor(ys.min()! * CGFloat(map.height))))
            let x1 = min(map.width, Int(ceil(xs.max()! * CGFloat(map.width))))
            let y1 = min(map.height, Int(ceil(ys.max()! * CGFloat(map.height))))
            let width = x1 - x0, height = y1 - y0
            guard width > 0, height > 0 else { throw DifferenceError.invalidSelection }
            var masked = [Float](repeating: 0, count: width * height)
            var changed = 0, valid = 0
            var sum: Double = 0
            for y in 0..<height {
                if y % 16 == 0 { try Task.checkCancellation() }
                for x in 0..<width {
                    let point = CGPoint(x: (CGFloat(x0 + x) + 0.5) / CGFloat(map.width),
                                        y: (CGFloat(y0 + y) + 0.5) / CGFloat(map.height))
                    guard selection.containsValidated(point) else { continue }
                    let value = map.values[(y0 + y) * map.width + x0 + x]
                    guard value.isFinite && (0...1).contains(value) else { throw DifferenceError.invalidRaster }
                    masked[y * width + x] = value
                    valid += 1; sum += Double(value)
                    if value > 0 && value >= configuration.threshold { changed += 1 }
                }
            }
            if selection.partitionMode == .automatic {
                let local = DifferenceMap(width: width, height: height, values: masked)
                let pieces = try RegionExtractor.extract(local, sourceSize: PixelSize(width: width, height: height), configuration: configuration)
                if !pieces.isEmpty {
                    for piece in pieces {
                        let rasterBounds = piece.pixelBounds.offsetBy(dx: CGFloat(x0), dy: CGFloat(y0))
                        let left = floor(rasterBounds.minX * CGFloat(sourceSize.width) / CGFloat(map.width))
                        let top = floor(rasterBounds.minY * CGFloat(sourceSize.height) / CGFloat(map.height))
                        let right = ceil(rasterBounds.maxX * CGFloat(sourceSize.width) / CGFloat(map.width))
                        let bottom = ceil(rasterBounds.maxY * CGFloat(sourceSize.height) / CGFloat(map.height))
                        output.append(DetectedRegion(pixelBounds: CGRect(x: left, y: top, width: right - left, height: bottom - top),
                            changedPixelCount: piece.changedPixelCount, meanDifference: piece.meanDifference, selection: selection))
                    }
                    continue
                }
                // Keep the user's scope even when segmentation finds no change.
                // ReverseEngine will return Unknown rather than silently omit it.
            }
            output.append(DetectedRegion(pixelBounds: selection.pixelBounds(in: sourceSize), changedPixelCount: changed,
                meanDifference: Float(sum / Double(max(1, valid))), selection: selection))
        }
        return output
    }
}
