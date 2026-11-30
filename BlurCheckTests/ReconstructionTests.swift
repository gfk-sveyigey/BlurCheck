import XCTest
import CoreGraphics
@testable import BlurCheck

final class ReconstructionTests: XCTestCase {
    private func full(_ source: CGImage) -> EffectRegion {
        EffectRegion(bounds: CGRect(x: 0, y: 0, width: source.width, height: source.height))
    }

    /// Independent block enumeration (no production simulator calls).
    private func pixelated(_ source: CGImage, size: Int, offsetX: Int = 0, offsetY: Int = 0) throws -> CGImage {
        let raw = try AnalysisRaster(image: source)
        var bytes = raw.rgba
        var groups = [String: [(Int, Int)]]()
        for y in 0..<raw.height { for x in 0..<raw.width {
            let gx = Int(floor(Double(x - offsetX) / Double(size)))
            let gy = Int(floor(Double(y - offsetY) / Double(size)))
            groups["\(gx),\(gy)", default: []].append((x, y))
        } }
        for points in groups.values {
            var sums = [Int](repeating: 0, count: 4)
            for (x, y) in points { for c in 0..<4 { sums[c] += Int(raw.rgba[(y * raw.width + x) * 4 + c]) } }
            for (x, y) in points { for c in 0..<4 {
                bytes[(y * raw.width + x) * 4 + c] = UInt8((Double(sums[c]) / Double(points.count)).rounded())
            } }
        }
        return try AnalysisRaster(width: raw.width, height: raw.height, rgba: bytes).makeImage()
    }

    func testEachSupportedEffectReconstructsKnownTruth() throws {
        let source = try EffectGroundTruth.texture(width: 64, height: 64)
        let cases: [(EffectParameters, CGImage)] = [
            (.gaussian(radius: 2.7), try EffectGroundTruth.gaussian(source, radius: 2.7)),
            (.solid(color: EffectColor(red: 0.2, green: 0.7, blue: 0.1)),
                try EffectGroundTruth.overlay(source, color: [0.2, 0.7, 0.1], alpha: 1)),
            (.alpha(color: EffectColor(red: 0.1, green: 0.6, blue: 0.3), opacity: 0.45),
                try EffectGroundTruth.overlay(source, color: [0.1, 0.6, 0.3], alpha: 0.45)),
            (.pixelation(blockSize: 8, offsetX: 3, offsetY: 5), try pixelated(source, size: 8, offsetX: 3, offsetY: 5))
        ]
        for (parameters, actual) in cases {
            let result = try ReconstructionEngine.reconstruct(original: source, actual: actual,
                layers: [ReconstructionLayer(region: full(source), steps: [parameters])])
            XCTAssertLessThan(result.metrics.mae, 1.1 / 255)
            XCTAssertGreaterThan(result.metrics.ssim, 0.995)
            XCTAssertLessThan(result.metrics.edge, 0.005)
            XCTAssertLessThan(result.residual.values.max() ?? 1, 2.0 / 255)
            XCTAssertLessThan(result.metrics.mae, result.baselineMetrics.mae)
            XCTAssertEqual(result.image.width, source.width)
        }
    }

    func testMultipleDifferentRegionsAndOutsidePreservation() throws {
        let source = try EffectGroundTruth.texture(width: 96, height: 80)
        let first = CGRect(x: 4, y: 8, width: 28, height: 24)
        let second = CGRect(x: 56, y: 40, width: 30, height: 28)
        let blurred = try EffectGroundTruth.gaussian(source, radius: 2)
        let part = try EffectGroundTruth.replacing(source, with: blurred, in: first)
        let actual = try EffectGroundTruth.overlay(part, color: [0, 0, 0], alpha: 0.5, region: second)
        let layers = [ReconstructionLayer(region: EffectRegion(bounds: first), steps: [.gaussian(radius: 2)]),
                      ReconstructionLayer(region: EffectRegion(bounds: second), steps: [.alpha(color: EffectColor(red: 0, green: 0, blue: 0), opacity: 0.5)])]
        let result = try ReconstructionEngine.reconstruct(original: source, actual: actual, layers: layers)
        XCTAssertLessThan(result.metrics.mae, 0.002)
        let a = try AnalysisRaster(image: source), b = try AnalysisRaster(image: result.image)
        for y in 0..<80 { for x in 0..<96 where !first.contains(CGPoint(x: x, y: y)) && !second.contains(CGPoint(x: x, y: y)) {
            let i = (y * 96 + x) * 4
            XCTAssertEqual(Array(a.rgba[i..<(i + 4)]), Array(b.rgba[i..<(i + 4)]))
        } }
    }

    func testSequentialCombinationAndOrderAreExplicit() throws {
        let source = try EffectGroundTruth.texture(width: 64, height: 64)
        let blurred = try EffectGroundTruth.gaussian(source, radius: 2)
        let actual = try EffectGroundTruth.overlay(blurred, color: [0.1, 0.6, 0.3], alpha: 0.4)
        let steps: [EffectParameters] = [.gaussian(radius: 2), .alpha(color: EffectColor(red: 0.1, green: 0.6, blue: 0.3), opacity: 0.4)]
        let result = try ReconstructionEngine.reconstruct(original: source, actual: actual,
            layers: [ReconstructionLayer(region: full(source), steps: steps)])
        XCTAssertLessThan(result.metrics.mae, 0.002)
        // Solid followed by alpha is not alpha followed by solid.
        let solid = EffectParameters.solid(color: EffectColor(red: 0, green: 0, blue: 0))
        let alpha = EffectParameters.alpha(color: EffectColor(red: 1, green: 1, blue: 1), opacity: 0.5)
        let forward = try ReconstructionEngine.render(original: source, layers: [ReconstructionLayer(region: full(source), steps: [solid, alpha])])
        let backward = try ReconstructionEngine.render(original: source, layers: [ReconstructionLayer(region: full(source), steps: [alpha, solid])])
        XCTAssertNotEqual(try AnalysisRaster(image: forward).rgba, try AnalysisRaster(image: backward).rgba)
    }

    func testPolygonMaskAndOverlappingLayerOrder() throws {
        let source = try EffectGroundTruth.texture(width: 64, height: 64)
        let selection = ManualSelection(vertices: [CGPoint(x: 0.1, y: 0.1), CGPoint(x: 0.9, y: 0.1), CGPoint(x: 0.5, y: 0.9)])
        let layer = ReconstructionLayer(region: EffectRegion(bounds: full(source).bounds, selection: selection),
            steps: [.solid(color: EffectColor(red: 1, green: 0, blue: 0))])
        let image = try ReconstructionEngine.render(original: source, layers: [layer])
        let a = try AnalysisRaster(image: source), b = try AnalysisRaster(image: image)
        for y in 0..<64 { for x in 0..<64 {
            let i = (y * 64 + x) * 4
            if selection.contains(CGPoint(x: (Double(x) + 0.5) / 64, y: (Double(y) + 0.5) / 64)) {
                XCTAssertEqual(Array(b.rgba[i..<(i + 4)]), [255, 0, 0, 255])
            } else { XCTAssertEqual(Array(b.rgba[i..<(i + 4)]), Array(a.rgba[i..<(i + 4)])) }
        } }
        let overlay = ReconstructionLayer(region: EffectRegion(bounds: CGRect(x: 16, y: 16, width: 32, height: 32)),
            steps: [.solid(color: EffectColor(red: 0, green: 0, blue: 1))])
        let ordered = try AnalysisRaster(image: ReconstructionEngine.render(original: source, layers: [layer, overlay]))
        XCTAssertEqual(Array(ordered.rgba[(32 * 64 + 32) * 4..<((32 * 64 + 32) * 4 + 4)]), [0, 0, 255, 255])
    }

    func testResidualDetectsWrongParametersAndDoesNotCopyActual() throws {
        let source = try EffectGroundTruth.texture(width: 64, height: 64)
        let actual = try EffectGroundTruth.overlay(source, color: [0, 0, 0], alpha: 0.5)
        let layers = [ReconstructionLayer(region: full(source), steps: [.alpha(color: EffectColor(red: 0, green: 0, blue: 0), opacity: 0.2)])]
        let a = try ReconstructionEngine.reconstruct(original: source, actual: actual, layers: layers)
        let otherActual = try EffectGroundTruth.overlay(source, color: [1, 1, 1], alpha: 1)
        let b = try ReconstructionEngine.reconstruct(original: source, actual: otherActual, layers: layers)
        XCTAssertEqual(try AnalysisRaster(image: a.image).rgba, try AnalysisRaster(image: b.image).rgba)
        XCTAssertGreaterThan(a.metrics.mae, 0.05)
        XCTAssertNotEqual(a.residual.values, b.residual.values)
        XCTAssertGreaterThan(a.residual.values.max() ?? 0, 0.02)
        let empty = try ReconstructionEngine.reconstruct(original: source, actual: actual, layers: [])
        XCTAssertEqual(try AnalysisRaster(image: empty.image).rgba, try AnalysisRaster(image: source).rgba)
        XCTAssertEqual(empty.metrics.mae, empty.baselineMetrics.mae)
    }

    func testJPEGResidualRetainsRealCompressionError() throws {
        let source = try EffectGroundTruth.texture(width: 64, height: 64)
        let clean = try EffectGroundTruth.gaussian(source, radius: 2.7)
        let compressed = try EffectGroundTruth.jpeg(clean, quality: 0.65)
        let result = try ReconstructionEngine.reconstruct(original: source, actual: compressed,
            layers: [ReconstructionLayer(region: full(source), steps: [.gaussian(radius: 2.7)])])
        XCTAssertGreaterThan(result.metrics.mae, 0)
        XCTAssertLessThan(result.metrics.mae, 0.06)
        XCTAssertLessThan(result.metrics.mae, result.baselineMetrics.mae)
    }

    func testPixelationDetectionKnownBlocksAndOffsets() throws {
        let source = try EffectGroundTruth.texture(width: 96, height: 80)
        for size in [4, 8, 12] {
            let actual = try pixelated(source, size: size, offsetX: 1, offsetY: 2)
            let input = try DetectorInput(originalImage: source, processedImage: actual, region: full(source))
            let best = try XCTUnwrap(PixelationDetector().candidates(for: input).first)
            XCTAssertEqual(best.parameters, .pixelation(blockSize: size, offsetX: 1, offsetY: 2))
            XCTAssertTrue(best.supported)
            XCTAssertLessThan(best.residuals.mae, 0.002)
        }
    }

    func testPixelationRegionUsesGlobalGridAndJPEGHasCandidates() throws {
        let source = try EffectGroundTruth.texture(width: 96, height: 80)
        let pixels = try pixelated(source, size: 8, offsetX: 3, offsetY: 5)
        let rect = CGRect(x: 13, y: 11, width: 55, height: 49)
        let actual = try EffectGroundTruth.replacing(source, with: pixels, in: rect)
        let result = try ReconstructionEngine.reconstruct(original: source, actual: actual,
            layers: [ReconstructionLayer(region: EffectRegion(bounds: rect), steps: [.pixelation(blockSize: 8, offsetX: 3, offsetY: 5)])])
        XCTAssertLessThan(result.metrics.mae, 0.002)
        let compressed = try EffectGroundTruth.jpeg(pixels, quality: 0.9)
        let input = try DetectorInput(originalImage: source, processedImage: compressed, region: full(source))
        let best = try XCTUnwrap(PixelationDetector().candidates(for: input).first)
        guard case let .pixelation(size, _, _) = best.parameters else { return XCTFail("Expected grid") }
        XCTAssertEqual(size, 8)
        XCTAssertLessThan(best.residuals.mae, 0.06)
    }

    func testUnknownIsNotAutoReconstructedAndBadParametersFail() throws {
        let source = try EffectGroundTruth.texture(width: 64, height: 64)
        let result = RegionEffectAnalysis(region: full(source), conclusion: .unknown, candidates: [], reason: "No evidence", evaluatedPixels: 0)
        XCTAssertTrue(ReconstructionEngine.suggestedLayers(from: [result]).isEmpty)
        let invalid = ReconstructionLayer(region: full(source), steps: [.gaussian(radius: .nan)])
        XCTAssertThrowsError(try ReconstructionEngine.render(original: source, layers: [invalid]))
        let smaller = try EffectGroundTruth.texture(width: 32, height: 32)
        XCTAssertThrowsError(try ReconstructionEngine.reconstruct(original: source, actual: smaller, layers: []))
    }
}
