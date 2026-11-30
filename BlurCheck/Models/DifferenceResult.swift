import Foundation
import CoreGraphics

/// All pixel coordinates use an upright image, origin at top-left.
struct DifferenceMap: Sendable {
    let width: Int
    let height: Int
    let values: [Float]
}

struct DetectedRegion: Identifiable, Sendable {
    let id = UUID()
    let pixelBounds: CGRect
    let changedPixelCount: Int // Number of above-threshold pixels in the analysis raster.
    let meanDifference: Float // Uncalibrated feature magnitude; never confidence.
    var selection: ManualSelection? = nil

    var effectRegion: EffectRegion { EffectRegion(id: id, bounds: pixelBounds, selection: selection) }
}

struct DifferenceResult: Sendable {
    let sourceSize: PixelSize
    let pixel: DifferenceMap
    let edge: DifferenceMap
    let structural: DifferenceMap // (1 - local SSIM) / 2, clamped to [0, 1].
    let combined: DifferenceMap
    let regions: [DetectedRegion]
    let heatmap: CGImage
    var smallDifferencePolicy = SmallDifferencePolicy.ignore
}

enum RegionPartitionMode: String, CaseIterable, Identifiable, Sendable {
    case whole
    case automatic
    var id: String { rawValue }
    var title: String { self == .whole ? "保持整体" : "允许自动分割" }
}

/// Coordinates are normalized to [0, 1], relative to the upright image.
struct ManualSelection: Identifiable, Equatable, Sendable {
    let id: UUID
    var vertices: [CGPoint]
    var isRectangle: Bool
    var partitionMode: RegionPartitionMode
    init(id: UUID = UUID(), vertices: [CGPoint], isRectangle: Bool = false, partitionMode: RegionPartitionMode = .whole) {
        self.id = id
        self.vertices = vertices
        self.isRectangle = isRectangle
        self.partitionMode = partitionMode
    }

    static func rectangle(from a: CGPoint, to b: CGPoint) -> ManualSelection {
        let x0 = min(a.x, b.x), x1 = max(a.x, b.x)
        let y0 = min(a.y, b.y), y1 = max(a.y, b.y)
        return ManualSelection(vertices: [CGPoint(x: x0, y: y0), CGPoint(x: x1, y: y0),
                                          CGPoint(x: x1, y: y1), CGPoint(x: x0, y: y1)], isRectangle: true)
    }

    func pixelBounds(in size: PixelSize) -> CGRect {
        let xs = vertices.map(\.x), ys = vertices.map(\.y)
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return .null }
        let left = floor(minX * CGFloat(size.width)), top = floor(minY * CGFloat(size.height))
        return CGRect(x: left, y: top, width: ceil(maxX * CGFloat(size.width)) - left,
                      height: ceil(maxY * CGFloat(size.height)) - top)
    }

    var isValid: Bool {
        guard vertices.count >= 3, vertices.allSatisfy({ $0.x.isFinite && $0.y.isFinite && (0...1).contains($0.x) && (0...1).contains($0.y) }) else { return false }
        var area: CGFloat = 0
        for i in vertices.indices {
            let a = vertices[i], b = vertices[(i + 1) % vertices.count]
            area += a.x * b.y - b.x * a.y
        }
        return abs(area) > 0.000001
    }

    func contains(_ point: CGPoint) -> Bool {
        guard isValid else { return false }
        return containsValidated(point)
    }

    /// Caller must validate the polygon once before a raster loop.
    func containsValidated(_ point: CGPoint) -> Bool {
        var inside = false
        var j = vertices.count - 1
        for i in vertices.indices {
            let a = vertices[i], b = vertices[j]
            if (a.y > point.y) != (b.y > point.y) {
                let crossing = (b.x - a.x) * (point.y - a.y) / (b.y - a.y) + a.x
                if point.x < crossing { inside.toggle() }
            }
            j = i
        }
        return inside
    }
}
