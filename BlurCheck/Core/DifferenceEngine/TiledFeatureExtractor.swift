import Foundation

/// Full-resolution output, bounded temporary feature buffers. Three-pixel halos
/// keep Sobel/SSIM windows identical across tile seams.
enum TiledFeatureExtractor {
    static func extract(_ a: AnalysisRaster, _ b: AnalysisRaster) throws -> (pixel: [Float], edge: [Float], structural: [Float]) {
        guard a.width == b.width, a.height == b.height else { throw DifferenceError.sizeMismatch }
        let w = a.width, h = a.height
        var pixel = [Float](repeating: 0, count: w * h)
        var edge = pixel, structural = pixel
        for y in stride(from: 0, to: h, by: 256) {
            for x in stride(from: 0, to: w, by: 256) {
                try Task.checkCancellation()
                let x1 = min(w, x + 256), y1 = min(h, y + 256)
                let left = max(0, x - 3), top = max(0, y - 3)
                let right = min(w, x1 + 3), bottom = min(h, y1 + 3)
                let ta = try crop(a, x: left, y: top, width: right - left, height: bottom - top)
                let tb = try crop(b, x: left, y: top, width: right - left, height: bottom - top)
                let p = FeatureExtractor.pixel(ta, tb)
                let la = try ta.luminanceValues(), lb = try tb.luminanceValues()
                let ea = try FeatureExtractor.edges(la, width: ta.width, height: ta.height)
                let eb = try FeatureExtractor.edges(lb, width: tb.width, height: tb.height)
                let s = try FeatureExtractor.structural(la, lb, width: ta.width, height: ta.height)
                for row in y..<y1 {
                    for column in x..<x1 {
                        let destination = row * w + column
                        let source = (row - top) * ta.width + column - left
                        pixel[destination] = p[source]
                        edge[destination] = abs(ea[source] - eb[source])
                        structural[destination] = s[source]
                    }
                }
            }
        }
        return (pixel, edge, structural)
    }

    private static func crop(_ raster: AnalysisRaster, x: Int, y: Int, width: Int, height: Int) throws -> AnalysisRaster {
        var bytes = [UInt8]()
        bytes.reserveCapacity(width * height * 4)
        for row in y..<(y + height) {
            let start = (row * raster.width + x) * 4
            bytes.append(contentsOf: raster.rgba[start..<(start + width * 4)])
        }
        return try AnalysisRaster(width: width, height: height, rgba: bytes)
    }
}
