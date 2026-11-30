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
        guard map.width > 0, map.height > 0, map.values.count == map.width * map.height,
              configuration.threshold > 0, configuration.threshold <= 1,
              configuration.minimumArea > 0, configuration.mergeGap >= 0 else { throw DifferenceError.invalidRaster }
        let w = map.width, h = map.height
        var visited = [Bool](repeating: false, count: w * h)
        var components: [Component] = []
        for start in map.values.indices {
            if start % 4096 == 0 { try Task.checkCancellation() }
            guard !visited[start], map.values[start] >= configuration.threshold else { continue }
            visited[start] = true
            var queue = [start], head = 0
            var component = Component(x0: start % w, y0: start / w, x1: start % w, y1: start / w, count: 0, sum: 0)
            while head < queue.count {
                if head % 4096 == 0 { try Task.checkCancellation() }
                let i = queue[head]; head += 1
                let x = i % w, y = i / w
                component.x0 = min(component.x0, x); component.x1 = max(component.x1, x)
                component.y0 = min(component.y0, y); component.y1 = max(component.y1, y)
                component.count += 1; component.sum += map.values[i]
                for ny in max(0, y - 1)...min(h - 1, y + 1) {
                    for nx in max(0, x - 1)...min(w - 1, x + 1) {
                        let neighbor = ny * w + nx
                        if !visited[neighbor], map.values[neighbor] >= configuration.threshold {
                            visited[neighbor] = true; queue.append(neighbor)
                        }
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
