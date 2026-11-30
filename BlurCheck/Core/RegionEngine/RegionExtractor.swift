import Foundation
import CoreGraphics

struct RegionConfiguration: Sendable {
    var threshold: Float = 0.06
    var minimumArea = 8 // Analysis pixels.
    var mergeGap = 2 // Analysis pixels, bounding-box gap.
}

enum RegionExtractor {
    private struct Component {
        var x0: Int, y0: Int, x1: Int, y1: Int, count: Int
        var sum: Float
        var rect: CGRect { CGRect(x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1) }
    }

    static func extract(_ map: DifferenceMap, sourceSize: PixelSize,
                        configuration: RegionConfiguration = RegionConfiguration()) throws -> [DetectedRegion] {
        guard map.width > 0, map.height > 0, map.width <= Int.max / map.height / 4, map.values.count == map.width * map.height,
              sourceSize.width > 0, sourceSize.height > 0,
              configuration.threshold.isFinite, configuration.threshold >= 0, configuration.threshold <= 1,
              configuration.minimumArea > 0, configuration.mergeGap >= 0 else { throw DifferenceError.invalidRaster }
        guard map.values.allSatisfy({ $0.isFinite && (0...1).contains($0) }) else { throw DifferenceError.invalidRaster }
        let w = map.width, h = map.height
        var visited = [Bool](repeating: false, count: w * h)
        var components: [Component] = []
        for start in map.values.indices {
            if start % 4096 == 0 { try Task.checkCancellation() }
            guard !visited[start], map.values[start] > 0, map.values[start] >= configuration.threshold else { continue }
            var stack = [start]
            var component = Component(x0: start % w, y0: start / w, x1: start % w, y1: start / w, count: 0, sum: 0)
            func eligible(_ x: Int, _ y: Int) -> Bool {
                !visited[y * w + x] && map.values[y * w + x] > 0 && map.values[y * w + x] >= configuration.threshold
            }
            while let seed = stack.popLast() {
                try Task.checkCancellation()
                let x = seed % w, y = seed / w
                guard eligible(x, y) else { continue }
                var left = x, right = x
                while left > 0 && eligible(left - 1, y) { left -= 1 }
                while right + 1 < w && eligible(right + 1, y) { right += 1 }
                for column in left...right {
                    let i = y * w + column
                    visited[i] = true; component.count += 1; component.sum += map.values[i]
                }
                component.x0 = min(component.x0, left); component.x1 = max(component.x1, right)
                component.y0 = min(component.y0, y); component.y1 = max(component.y1, y)
                for neighborY in [y - 1, y + 1] where neighborY >= 0 && neighborY < h {
                    var inRun = false
                    for column in max(0, left - 1)...min(w - 1, right + 1) {
                        if eligible(column, neighborY) {
                            if !inRun { stack.append(neighborY * w + column) }
                            inRun = true
                        } else { inRun = false }
                    }
                }
            }
            if component.count >= configuration.minimumArea {
                guard components.count < 1024 else { throw DifferenceError.tooManyRegions }
                components.append(component)
            }
        }
        // Repeated unions also merge chains; deterministic ordering is preserved.
        var i = 0
        while i < components.count {
            try Task.checkCancellation()
            var merged = false
            for j in (i + 1)..<components.count {
                let a = components[i], b = components[j]
                let dx = max(0, max(a.x0 - b.x1 - 1, b.x0 - a.x1 - 1))
                let dy = max(0, max(a.y0 - b.y1 - 1, b.y0 - a.y1 - 1))
                if dx <= configuration.mergeGap && dy <= configuration.mergeGap {
                    components[i] = Component(x0: min(a.x0, b.x0), y0: min(a.y0, b.y0),
                        x1: max(a.x1, b.x1), y1: max(a.y1, b.y1), count: a.count + b.count, sum: a.sum + b.sum)
                    components.remove(at: j); merged = true; break
                }
            }
            if merged { i = 0 } else { i += 1 }
        }
        let sx = Double(sourceSize.width) / Double(w), sy = Double(sourceSize.height) / Double(h)
        return components.map { c in
            let x0 = floor(Double(c.x0) * sx), y0 = floor(Double(c.y0) * sy)
            let x1 = ceil(Double(c.x1 + 1) * sx), y1 = ceil(Double(c.y1 + 1) * sy)
            return DetectedRegion(pixelBounds: CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0),
                                  changedPixelCount: c.count, meanDifference: c.sum / Float(c.count))
        }
    }
}
