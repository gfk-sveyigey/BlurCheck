import XCTest
import CoreGraphics
@testable import BlurCheck

final class ReverseOptimizationTests: XCTestCase {
    private func content(_ index: Int) throws -> CGImage {
        try EffectGroundTruth.image(width: 64, height: 64) { x, y in
            let value: Int
            switch index {
            case 0: value = 25 + (x * 73 + y * 151 + x * y * 19) % 200
            case 1: value = 30 + ((x / 7 + y / 9) % 2) * 140 + (x * 3 + y * 5) % 35
            default: value = 25 + (x * 2 + y) % 160 + ((x / 13 + y / 11) % 2) * 35
            }
            return [UInt8(value), UInt8(value), UInt8(value), 255]
        }
    }

    private func input(_ source: CGImage, _ actual: CGImage) throws -> DetectorInput {
        try DetectorInput(originalImage: source, processedImage: actual,
            region: EffectRegion(bounds: CGRect(x: 0, y: 0, width: 64, height: 64)))
    }

    func testOffGridGaussianAcrossContentsAndStrengths() throws {
        for index in 0..<3 {
            let source = try content(index)
            let radii: [Float] = [0.8, 2.7, 6.4]
            for radius in radii {
                let actual = try EffectGroundTruth.gaussian(source, radius: radius)
                let candidates = try GaussianBlurDetector().candidates(for: input(source, actual))
                let best = try XCTUnwrap(candidates.first)
                guard case let .gaussian(estimated) = best.parameters else { return XCTFail("Expected radius") }
                XCTAssertEqual(estimated, radius, accuracy: max(0.2, radius * 0.1))
                XCTAssertLessThan(best.residuals.mae, 0.02)
                let trace = try XCTUnwrap(best.optimization)
                XCTAssertLessThanOrEqual(trace.finalError, trace.initialError + 0.000001)
                XCTAssertGreaterThan(trace.evaluations, 10)
            }
        }
    }

    func testAlphaAndSolidAcrossContentsAndCompression() throws {
        for index in 0..<3 {
            let source = try content(index)
            let color: [Float] = [0.17, 0.63, 0.29]
            let strengths: [Float] = [0.15, 0.45, 0.85]
            for alpha in strengths {
                let clean = try EffectGroundTruth.overlay(source, color: color, alpha: alpha)
                let qualities: [Float] = [1, 0.9, 0.65]
                for quality in qualities {
                    let actual = quality == 1 ? clean : try EffectGroundTruth.jpeg(clean, quality: quality)
                    let candidates = try AlphaMaskDetector().candidates(for: input(source, actual))
                    let best = try XCTUnwrap(candidates.first)
                    guard case let .alpha(estimatedColor, estimated) = best.parameters else { return XCTFail("Expected alpha") }
                    XCTAssertEqual(estimated, alpha, accuracy: quality == 1 ? 0.03 : 0.12)
                    for channel in 0..<3 {
                        XCTAssertEqual(estimatedColor.components[channel], color[channel], accuracy: quality == 1 ? 0.04 : 0.15)
                    }
                    let trace = try XCTUnwrap(best.optimization)
                    XCTAssertLessThanOrEqual(trace.finalError, trace.initialError + 0.000001)
                    XCTAssertTrue(best.residuals.ssim.isFinite)
                }
            }
            let actual = try EffectGroundTruth.jpeg(EffectGroundTruth.overlay(source, color: color, alpha: 1), quality: 0.65)
            let solid = try XCTUnwrap(SolidMaskDetector().candidates(for: input(source, actual)).first)
            guard case let .solid(estimate) = solid.parameters else { return XCTFail("Expected color") }
            for channel in 0..<3 { XCTAssertEqual(estimate.components[channel], color[channel], accuracy: 0.03) }
        }
    }

    func testCompressedGaussianProducesFiniteMeasuredResiduals() throws {
        let source = try content(1)
        let actual = try EffectGroundTruth.jpeg(EffectGroundTruth.gaussian(source, radius: 2.7), quality: 0.65)
        let best = try XCTUnwrap(GaussianBlurDetector().candidates(for: input(source, actual)).first)
        guard case let .gaussian(radius) = best.parameters else { return XCTFail("Expected Gaussian") }
        XCTAssertEqual(radius, 2.7, accuracy: 0.8)
        XCTAssertLessThan(best.residuals.mae, 0.06)
        XCTAssertTrue(best.residuals.combined.isFinite)
    }

    func testMetricDefinitionsAndMatchScoreIsNotProbability() throws {
        let source = try EffectGroundTruth.image(width: 16, height: 16) { _, _ in [0, 0, 0, 255] }
        let white = try EffectGroundTruth.image(width: 16, height: 16) { _, _ in [255, 255, 255, 255] }
        let a = try AnalysisRaster(image: source), b = try AnalysisRaster(image: white)
        let support = [Bool](repeating: true, count: 256)
        let features = try EffectFeatures.extract(b, support: support)
        let identity = try ModelEvaluator.residuals(predicted: b, actual: b, support: support, actualFeatures: features)
        XCTAssertEqual(identity.mae, 0); XCTAssertEqual(identity.mse, 0)
        XCTAssertEqual(identity.ssim, 1, accuracy: 0.00001); XCTAssertEqual(identity.edge, 0)
        let error = try ModelEvaluator.residuals(predicted: a, actual: b, support: support, actualFeatures: features)
        XCTAssertEqual(error.mae, 1, accuracy: 0.00001); XCTAssertEqual(error.mse, 1, accuracy: 0.00001)
        XCTAssertEqual(error.ssim, 0.0001 / 1.0001, accuracy: 0.00001)
        XCTAssertThrowsError(try ModelEvaluator.residuals(predicted: a, actual: b, support: [], actualFeatures: features))
    }

    func testSearchBoundaryAndConfigurationValidation() throws {
        let source = try content(0)
        let actual = try EffectGroundTruth.gaussian(source, radius: 5)
        var config = ReverseSearchConfiguration(); config.gaussianRadius = 0.25...2
        let best = try XCTUnwrap(GaussianBlurDetector(configuration: config).candidates(for: input(source, actual)).first)
        XCTAssertTrue(try XCTUnwrap(best.optimization).atSearchBoundary)
        config.scalarIterations = -1
        XCTAssertThrowsError(try ReverseEngine(configuration: config).analyze(original: source, processed: actual, regions: []))
    }
}
