import XCTest
import CoreGraphics
@testable import BlurCheck

final class GradientBlurTests: XCTestCase {
    /// Independent spatially varying truth: each column/row selects its own CI
    /// Gaussian radius. Does not use the production scale interpolation/renderer.
    private func truth(_ source: CGImage, horizontal: Bool, maximum: Float) throws -> CGImage {
        let raw = try AnalysisRaster(image: source)
        let count = horizontal ? raw.width : raw.height
        var bytes = raw.rgba
        for position in 0..<count {
            let radius = maximum * (Float(position) + 0.5) / Float(count)
            let blurred = try AnalysisRaster(image: EffectGroundTruth.gaussian(source, radius: radius))
            for y in 0..<raw.height { for x in 0..<raw.width where (horizontal ? x : y) == position {
                let i = (y * raw.width + x) * 4
                for c in 0..<4 { bytes[i + c] = blurred.rgba[i + c] }
            } }
        }
        return try AnalysisRaster(width: raw.width, height: raw.height, rgba: bytes).makeImage()
    }
    private func input(_ source: CGImage, _ actual: CGImage) throws -> DetectorInput {
        try DetectorInput(originalImage: source, processedImage: actual,
            region: EffectRegion(bounds: CGRect(x: 0, y: 0, width: source.width, height: source.height),
                selection: .rectangle(from: .zero, to: CGPoint(x: 1, y: 1))))
    }
    func testIndependentVariableKernelReconstruction() throws {
        let source = try EffectGroundTruth.texture(width: 48, height: 40)
        for horizontal in [true, false] {
            let actual = try truth(source, horizontal: horizontal, maximum: 12)
            let data = try input(source, actual)
            let parameters = GradientBlurParameters(geometry: .linear(angle: horizontal ? 0 : .pi / 2, start: 0, end: 1), startRadius: 0, endRadius: 12)
            let rendered = try EffectSimulator.render(.gradientBlur(parameters), input: data)
            let metrics = try ModelEvaluator.residuals(predicted: rendered, actual: data.processed, support: data.support, actualFeatures: data.processedFeatures)
            XCTAssertLessThan(metrics.mae, 0.04)
            XCTAssertLessThan(metrics.combined, data.baseline.combined)
        }
    }
    func testRadialReconstructionAgainstIndependentKernelSamples() throws {
        let source = try EffectGroundTruth.texture(width: 32, height: 32)
        let original = try AnalysisRaster(image: source)
        var bytes = original.rgba
        // Independent radial field, quantized to 32 direct Gaussian radii.
        for level in 0...32 {
            let radius = Float(level) * 12 / 32
            let raster = level == 0 ? original : try AnalysisRaster(image: EffectGroundTruth.gaussian(source, radius: radius))
            for y in 0..<32 { for x in 0..<32 {
                let dx = (Float(x) + 0.5) / 32 - 0.5
                let dy = (Float(y) + 0.5) / 32 - 0.5
                let t = min(1, sqrt(dx * dx + dy * dy))
                guard Int((t * 32).rounded()) == level else { continue }
                let i = (y * 32 + x) * 4
                for c in 0..<4 { bytes[i + c] = raster.rgba[i + c] }
            } }
        }
        let actual = try AnalysisRaster(width: 32, height: 32, rgba: bytes).makeImage()
        let data = try input(source, actual)
        let p = GradientBlurParameters(geometry: .radial(center: CGPoint(x: 0.5, y: 0.5), radius: 1), startRadius: 0, endRadius: 12)
        let prediction = try EffectSimulator.render(.gradientBlur(p), input: data)
        let metrics = try ModelEvaluator.residuals(predicted: prediction, actual: data.processed, support: data.support, actualFeatures: data.processedFeatures)
        XCTAssertLessThan(metrics.mae, 0.04)
    }
    func testKnownRadiusFieldSearch() throws {
        let source = try EffectGroundTruth.texture(width: 48, height: 40)
        let actual = try truth(source, horizontal: true, maximum: 12)
        let best = try XCTUnwrap(GradientBlurDetector().candidates(for: input(source, actual)).first)
        guard case let .gradientBlur(p) = best.parameters else { return XCTFail("Expected variable radius model") }
        XCTAssertEqual(p.startRadius, 0, accuracy: 2)
        XCTAssertEqual(p.endRadius, 12, accuracy: 5)
        XCTAssertLessThan(best.residuals.mae, 0.04)
    }
    func testUniformBlurNotConfirmedAsGradient() throws {
        let source = try EffectGroundTruth.texture(width: 48, height: 40)
        let actual = try EffectGroundTruth.gaussian(source, radius: 4)
        XCTAssertFalse(try GradientBlurDetector().candidates(for: input(source, actual)).contains(where: \.supported))
    }
    func testCompressedGradientRetainsEvaluatedCandidates() throws {
        let source = try EffectGroundTruth.texture(width: 48, height: 40)
        let actual = try EffectGroundTruth.jpeg(truth(source, horizontal: false, maximum: 12), quality: 0.85)
        let data = try input(source, actual)
        let best = try XCTUnwrap(GradientBlurDetector().candidates(for: data).first)
        XCTAssertLessThan(best.residuals.combined, data.baseline.combined)
        XCTAssertTrue(best.matchScore.isFinite)
    }
    func testTexturelessInputAbstains() throws {
        let source = try EffectGroundTruth.image(width: 32, height: 32) { _, _ in [80, 80, 80, 255] }
        XCTAssertTrue(try GradientBlurDetector().candidates(for: input(source, source)).isEmpty)
    }
}
