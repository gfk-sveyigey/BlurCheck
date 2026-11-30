import XCTest
import CoreGraphics
@testable import BlurCheck

final class DifferenceEngineTests: XCTestCase {
    private func raster(width: Int = 96, height: Int = 80,
                        pixel: (Int, Int) -> (UInt8, UInt8, UInt8, UInt8)) throws -> AnalysisRaster {
        var bytes = [UInt8]()
        for y in 0..<height {
            for x in 0..<width {
                let p = pixel(x, y)
                bytes.append(contentsOf: [p.0, p.1, p.2, p.3])
            }
        }
        return try AnalysisRaster(width: width, height: height, rgba: bytes)
    }

    private func iou(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let overlap = a.intersection(b)
        let area = overlap.isNull ? 0 : overlap.width * overlap.height
        return area / (a.width * a.height + b.width * b.height - area)
    }

    func testIdenticalTextureHasZeroDifference() throws {
        let a = try raster { x, y in let v = UInt8((x * 13 + y * 19) % 256); return (v, v, v, 255) }
        let result = try DifferenceEngine.analyze(original: a, processed: a)
        XCTAssertTrue(result.regions.isEmpty)
        XCTAssertLessThan(result.combined.values.max()!, 0.00001)
        XCTAssertLessThan(result.structural.values.max()!, 0.00001)
    }

    func testRectangleLocalizationAndSourceCoordinates() throws {
        let truth = CGRect(x: 24, y: 20, width: 32, height: 28)
        let a = try raster { _, _ in (30, 30, 30, 255) }
        let b = try raster { x, y in truth.contains(CGPoint(x: x, y: y)) ? (220, 220, 220, 255) : (30, 30, 30, 255) }
        let result = try DifferenceEngine.analyze(original: a, processed: b, sourceSize: PixelSize(width: 960, height: 800))
        XCTAssertEqual(result.regions.count, 1)
        let region = try XCTUnwrap(result.regions.first)
        XCTAssertGreaterThan(iou(region.pixelBounds, CGRect(x: 240, y: 200, width: 320, height: 280)), 0.65)
        XCTAssertGreaterThan(result.pixel.values[30 * 96 + 30], 0.7)
        XCTAssertGreaterThan(result.edge.values.max()!, 0.3)
        XCTAssertGreaterThan(result.structural.values.max()!, 0.1)
    }

    func testMultipleRegionsStaySeparate() throws {
        let a = try raster { _, _ in (0, 0, 0, 255) }
        let boxes = [CGRect(x: 8, y: 8, width: 16, height: 16), CGRect(x: 64, y: 48, width: 20, height: 20)]
        let b = try raster { x, y in boxes.contains { $0.contains(CGPoint(x: x, y: y)) } ? (255, 255, 255, 255) : (0, 0, 0, 255) }
        let result = try DifferenceEngine.analyze(original: a, processed: b)
        XCTAssertEqual(result.regions.count, 2)
        for box in boxes { XCTAssertGreaterThan(result.regions.map { iou($0.pixelBounds, box) }.max() ?? 0, 0.6) }
    }

    func testStructuralChangeWithoutMeanColorChange() throws {
        let a = try raster { x, _ in x % 2 == 0 ? (0, 0, 0, 255) : (255, 255, 255, 255) }
        let b = try raster { _, y in y % 2 == 0 ? (0, 0, 0, 255) : (255, 255, 255, 255) }
        let result = try DifferenceEngine.analyze(original: a, processed: b)
        XCTAssertGreaterThan(result.structural.values.reduce(0, +) / Float(result.structural.values.count), 0.4)
        XCTAssertFalse(result.regions.isEmpty)
    }

    func testManualRectangleAndPolygonRestrictUnion() throws {
        let a = try raster { _, _ in (0, 0, 0, 255) }
        let b = try raster { _, _ in (255, 255, 255, 255) }
        let rectangle = ManualSelection.rectangle(from: CGPoint(x: 0.1, y: 0.1), to: CGPoint(x: 0.3, y: 0.3))
        let polygon = ManualSelection(vertices: [CGPoint(x: 0.6, y: 0.6), CGPoint(x: 0.9, y: 0.6), CGPoint(x: 0.75, y: 0.9)])
        let result = try DifferenceEngine.analyze(original: a, processed: b, selections: [rectangle, polygon])
        XCTAssertEqual(result.regions.count, 2)
        for y in 0..<80 {
            for x in 0..<96 {
                let point = CGPoint(x: (Double(x) + 0.5) / 96, y: (Double(y) + 0.5) / 80)
                if !rectangle.contains(point) && !polygon.contains(point) { XCTAssertEqual(result.combined.values[y * 96 + x], 0) }
            }
        }
    }

    func testAlphaOnlyDifferenceAndLowNoise() throws {
        let a = try raster { _, _ in (0, 0, 0, 255) }
        let b = try raster { x, y in (0, 0, 0, x >= 24 && x < 56 && y >= 20 && y < 48 ? 64 : 255) }
        XCTAssertEqual(try DifferenceEngine.analyze(original: a, processed: b).regions.count, 1)
        let noise = try raster { x, y in let v = UInt8((x * 7 + y * 3) % 3); return (v, v, v, 255) }
        XCTAssertTrue(try DifferenceEngine.analyze(original: a, processed: noise).regions.isEmpty)
    }

    func testRegionFilteringMergingAndBorder() throws {
        var values = [Float](repeating: 0, count: 20 * 20)
        for y in 0..<4 { for x in 0..<4 { values[y * 20 + x] = 1 } }
        for y in 0..<4 { for x in 6..<10 { values[y * 20 + x] = 1 } }
        values[399] = 1
        let regions = try RegionExtractor.extract(DifferenceMap(width: 20, height: 20, values: values), sourceSize: PixelSize(width: 20, height: 20))
        XCTAssertEqual(regions.count, 1)
        XCTAssertEqual(regions.first?.pixelBounds, CGRect(x: 0, y: 0, width: 10, height: 4))
        XCTAssertEqual(regions.first?.changedPixelCount, 32)
    }

    func testMultiscaleAndInvalidInput() throws {
        let a = try raster(width: 17, height: 13) { _, _ in (0, 0, 0, 255) }
        let b = try raster(width: 17, height: 13) { x, y in x == 8 && y == 6 ? (255, 255, 255, 255) : (0, 0, 0, 255) }
        var one = DifferenceConfiguration(); one.scaleCount = 1
        let base = try DifferenceEngine.analyze(original: a, processed: b, configuration: one)
        let multi = try DifferenceEngine.analyze(original: a, processed: b)
        XCTAssertNotEqual(base.combined.values, multi.combined.values)
        XCTAssertEqual(multi.combined.values.count, 17 * 13)
        XCTAssertTrue(multi.combined.values.allSatisfy { $0.isFinite && $0 >= 0 && $0 <= 1 })
        let mismatch = try raster(width: 16, height: 13) { _, _ in (0, 0, 0, 255) }
        XCTAssertThrowsError(try DifferenceEngine.analyze(original: a, processed: mismatch))
        XCTAssertThrowsError(try DifferenceEngine.analyze(original: a, processed: b, selections: [ManualSelection(vertices: [])]))
        one.scaleCount = 0
        XCTAssertThrowsError(try DifferenceEngine.analyze(original: a, processed: b, configuration: one))
    }

    func testHeatmapFixedScaleAndRasterOrientation() throws {
        let map = DifferenceMap(width: 2, height: 2, values: [0, 1, 0.5, 0])
        let image = try HeatmapRenderer.render(map)
        let raster = try AnalysisRaster(image: image)
        XCTAssertEqual(Array(raster.rgba[0..<4]), [0, 0, 0, 255])
        XCTAssertEqual(Array(raster.rgba[4..<8]), [255, 255, 255, 255])
        XCTAssertEqual(Array(raster.rgba[12..<16]), [0, 0, 0, 255])
    }

    func testAnalysisRasterPerformance() throws {
        let a = try raster(width: 512, height: 512) { x, y in
            let value = UInt8((x * 13 + y * 7) % 256)
            return (value, value, value, 255)
        }
        let b = try raster(width: 512, height: 512) { x, y in
            let value = UInt8((x * 13 + y * 7) % 256)
            return x >= 128 && x < 384 && y >= 128 && y < 384 ? (80, 80, 80, 255) : (value, value, value, 255)
        }
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: [XCTClockMetric(), XCTMemoryMetric()], options: options) {
            do {
                let result = try DifferenceEngine.analyze(original: a, processed: b)
                XCTAssertFalse(result.regions.isEmpty)
            } catch { XCTFail("Performance fixture failed: \(error)") }
        }
    }

    func testSSIMMatchesDirectWindowAtTileSeams() throws {
        let a = try raster(width: 270, height: 12) { x, y in
            let v = UInt8((x * 13 + y * 7) % 256); return (v, v, v, 255)
        }
        let b = try raster(width: 270, height: 12) { x, y in
            let v = UInt8((x * 17 + y * 11) % 256); return (v, v, v, 255)
        }
        let maps = try TiledFeatureExtractor.extract(a, b)
        let ga = try a.luminanceValues(), gb = try b.luminanceValues()
        for (x, y) in [(0, 0), (255, 6), (256, 6), (269, 11)] {
            var av = [Double](), bv = [Double]()
            for yy in max(0, y - 3)..<min(12, y + 4) {
                for xx in max(0, x - 3)..<min(270, x + 4) {
                    av.append(Double(ga[yy * 270 + xx])); bv.append(Double(gb[yy * 270 + xx]))
                }
            }
            let n = Double(av.count), ma = av.reduce(0, +) / n, mb = bv.reduce(0, +) / n
            let va = av.reduce(0) { $0 + ($1 - ma) * ($1 - ma) } / n
            let vb = bv.reduce(0) { $0 + ($1 - mb) * ($1 - mb) } / n
            let covariance = zip(av, bv).reduce(0.0) { $0 + ($1.0 - ma) * ($1.1 - mb) } / n
            let ssim = ((2 * ma * mb + 0.0001) * (2 * covariance + 0.0009)) /
                ((ma * ma + mb * mb + 0.0001) * (va + vb + 0.0009))
            XCTAssertEqual(maps.structural[y * 270 + x], Float((1 - ssim) / 2), accuracy: 0.00001)
        }
    }

    func testCancelledAnalysisStops() async throws {
        let a = try raster { _, _ in (0, 0, 0, 255) }
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try DifferenceEngine.analyze(original: a, processed: a)
        }
        do { _ = try await task.value; XCTFail("Expected cancellation") }
        catch is CancellationError { }
    }
}
