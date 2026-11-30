import Foundation
import CoreGraphics

/// Grid origin is in upright full-image pixels. Each block uses its source mean.
/// Region boundaries do not shift the grid or truncate source sampling.
enum PixelationSimulator {
    static func render(source: CGImage, bounds: CGRect, blockSize: Int, offsetX: Int, offsetY: Int) throws -> AnalysisRaster {
        guard (2...512).contains(blockSize), (0..<blockSize).contains(offsetX), (0..<blockSize).contains(offsetY) else {
            throw ReconstructionError.invalidParameters
        }
        let frame = CGRect(x: 0, y: 0, width: source.width, height: source.height)
        guard frame.contains(bounds), bounds.width > 0, bounds.height > 0 else { throw ReconstructionError.invalidRegion }
        let rect = bounds.integral.intersection(frame)
        let left = Int(rect.minX), top = Int(rect.minY), right = Int(rect.maxX), bottom = Int(rect.maxY)
        func gridStart(_ value: Int, _ offset: Int) -> Int {
            Int(floor(Double(value - offset) / Double(blockSize))) * blockSize + offset
        }
        let gridX = gridStart(left, offsetX), gridY = gridStart(top, offsetY)
        let halo = CGRect(x: max(0, gridX), y: max(0, gridY),
            width: min(source.width, gridStart(right - 1, offsetX) + blockSize) - max(0, gridX),
            height: min(source.height, gridStart(bottom - 1, offsetY) + blockSize) - max(0, gridY))
        guard let crop = source.cropping(to: halo) else { throw DifferenceError.invalidRaster }
        let raw = try AnalysisRaster(image: crop)
        let width = right - left, height = bottom - top
        var output = [UInt8](repeating: 0, count: width * height * 4)
        for gy in stride(from: gridY, to: bottom, by: blockSize) {
            try Task.checkCancellation()
            for gx in stride(from: gridX, to: right, by: blockSize) {
                let x0 = max(0, gx), x1 = min(source.width, gx + blockSize)
                let y0 = max(0, gy), y1 = min(source.height, gy + blockSize)
                var sums = [UInt64](repeating: 0, count: 4)
                for y in y0..<y1 { for x in x0..<x1 {
                    let i = ((y - Int(halo.minY)) * raw.width + x - Int(halo.minX)) * 4
                    for c in 0..<4 { sums[c] += UInt64(raw.rgba[i + c]) }
                } }
                let n = UInt64((x1 - x0) * (y1 - y0))
                let color = sums.map { UInt8(($0 + n / 2) / n) }
                for y in max(top, y0)..<min(bottom, y1) {
                    for x in max(left, x0)..<min(right, x1) {
                        let i = ((y - top) * width + x - left) * 4
                        for c in 0..<4 { output[i + c] = color[c] }
                    }
                }
            }
        }
        return try AnalysisRaster(width: width, height: height, rgba: output)
    }
}
