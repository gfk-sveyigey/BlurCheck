import XCTest
import CoreGraphics
@testable import BlurCheck

final class EffectDetectorTests: XCTestCase {
    private func analyze(_ source: CGImage, _ actual: CGImage, bounds: CGRect? = nil) throws -> RegionEffectAnalysis {
        let rect = bounds ?? CGRect(x: 0, y: 0, width: source.width, height: source.height)
        return try XCTUnwrap(ReverseEngine().analyze(original: source, processed: actual, regions: [EffectRegion(bounds: rect)]).first)
    }

    func testKnownGaussianRadiiAndModelReconstruction() throws {
        let source = try EffectGroundTruth.texture()
        let radii: [Float] = [1, 3, 7]
        for radius in radii {
            let actual = try EffectGroundTruth.gaussian(source, radius: radius)
            let result = try analyze(source, actual)
            let best = try XCTUnwrap(result.candidates.first(where: { $0.supported }))
            XCTAssertEqual(best.parameters.kind, .gaussianBlur)
            guard case let .gaussian(estimate) = best.parameters else { return XCTFail("Expected Gaussian parameters") }
            XCTAssertEqual(estimate, radius, accuracy: 0.6)
            XCTAssertLessThan(best.residuals.mae, 0.012)
            XCTAssertLessThan(best.residuals.frequency, 0.05)
            XCTAssertNotEqual(result.conclusion, .unknown)
        }
    }

    func testBlackWhiteAndColoredSolidMasks() throws {
        let source = try EffectGroundTruth.texture()
        let colors: [[Float]] = [[0, 0, 0], [1, 1, 1], [0.1, 0.8, 0.2]]
        for color in colors {
            let actual = try EffectGroundTruth.overlay(source, color: color, alpha: 1)
            let result = try analyze(source, actual)
            let best = try XCTUnwrap(result.candidates.first(where: { $0.supported }))
            guard case let .solid(estimate) = best.parameters else { return XCTFail("Expected Solid Mask") }
            for c in 0..<3 { XCTAssertEqual(estimate.components[c], color[c], accuracy: 1.1 / 255) }
            XCTAssertLessThan(best.residuals.mae, 0.005)
            XCTAssertEqual(result.conclusion, .candidate(.solidMask))
        }
    }

    func testKnownAlphaAndColorEstimation() throws {
        let source = try EffectGroundTruth.texture()
        let color: [Float] = [0.12, 0.74, 0.28]
        let opacities: [Float] = [0.25, 0.5, 0.75]
        for opacity in opacities {
            let actual = try EffectGroundTruth.overlay(source, color: color, alpha: opacity)
            let result = try analyze(source, actual)
            let best = try XCTUnwrap(result.candidates.first(where: { $0.supported }))
            guard case let .alpha(estimateColor, estimateAlpha) = best.parameters else { return XCTFail("Expected Alpha Mask") }
            XCTAssertEqual(estimateAlpha, opacity, accuracy: 0.025)
            for c in 0..<3 { XCTAssertEqual(estimateColor.components[c], color[c], accuracy: 0.025) }
            XCTAssertLessThan(best.residuals.mae, 0.008)
            XCTAssertNotEqual(result.conclusion, .unknown)
        }
    }

    func testSeparateRegionsGetDifferentEffects() throws {
        let source = try EffectGroundTruth.texture(width: 128, height: 96)
        let blurRect = CGRect(x: 8, y: 8, width: 44, height: 36)
        let maskRect = CGRect(x: 76, y: 52, width: 36, height: 28)
        let blurred = try EffectGroundTruth.gaussian(source, radius: 3)
        let partial = try EffectGroundTruth.replacing(source, with: blurred, in: blurRect)
        let actual = try EffectGroundTruth.overlay(partial, color: [0, 0, 0], alpha: 1, region: maskRect)
        let regions = [EffectRegion(bounds: blurRect), EffectRegion(bounds: maskRect)]
        let results = try ReverseEngine().analyze(original: source, processed: actual, regions: regions)
        XCTAssertEqual(results.count, 2)
        XCTAssertEqual(results[0].candidates.first(where: \.supported)?.parameters.kind, .gaussianBlur)
        XCTAssertEqual(results[1].conclusion, .candidate(.solidMask))
    }

    func testUnsupportedEffectAndUnidentifiableFlatInputReturnUnknown() throws {
        let source = try EffectGroundTruth.texture()
        let pixels = try AnalysisRaster(image: source)
        let inverted = try EffectGroundTruth.image { x, y in
            let i = (y * source.width + x) * 4
            return [255 - pixels.rgba[i], 255 - pixels.rgba[i + 1], 255 - pixels.rgba[i + 2], 255]
        }
        XCTAssertEqual(try analyze(source, inverted).conclusion, .unknown)
        let flat = try EffectGroundTruth.image { _, _ in [60, 60, 60, 255] }
        let changed = try EffectGroundTruth.overlay(flat, color: [0, 0, 0], alpha: 0.5)
        XCTAssertEqual(try analyze(flat, changed).conclusion, .unknown)
        XCTAssertEqual(try analyze(source, source).conclusion, .unknown)
    }

    func testJPEGInterferenceKeepsMeasuredCandidates() throws {
        let source = try EffectGroundTruth.image { x, y in
            let value = UInt8(30 + (x * 73 + y * 151 + x * y * 19) % 120 + ((x / 11 + y / 9) % 2) * 60)
            return [value, value, value, 255]
        }
        let actual = try EffectGroundTruth.jpeg(EffectGroundTruth.overlay(source, color: [0.2, 0.6, 0.3], alpha: 0.5))
        let result = try analyze(source, actual)
        let alpha = try XCTUnwrap(result.candidates.first { $0.parameters.kind == .alphaMask })
        guard case let .alpha(_, opacity) = alpha.parameters else { return XCTFail("Missing alpha") }
        XCTAssertEqual(opacity, 0.5, accuracy: 0.08)
        XCTAssertLessThan(alpha.residuals.mae, 0.05)
        // Compression is outside the candidate renderer; never force a classification.
        XCTAssertTrue(alpha.residuals.combined.isFinite)
    }

    func testPolygonOnlyAnalyzesItsOwnPixelsAndInvalidInputsThrow() throws {
        let source = try EffectGroundTruth.texture()
        let actual = try EffectGroundTruth.overlay(source, color: [0, 0, 0], alpha: 1)
        let selection = ManualSelection(vertices: [CGPoint(x: 0.2, y: 0.2), CGPoint(x: 0.8, y: 0.2), CGPoint(x: 0.5, y: 0.8)])
        let region = EffectRegion(bounds: CGRect(x: 0, y: 0, width: 96, height: 80), selection: selection)
        let result = try XCTUnwrap(ReverseEngine().analyze(original: source, processed: actual, regions: [region]).first)
        XCTAssertEqual(result.conclusion, .candidate(.solidMask))
        XCTAssertLessThan(result.evaluatedPixels, 96 * 80 / 2)
        let invalid = EffectRegion(bounds: CGRect(x: -1, y: 0, width: 10, height: 10))
        XCTAssertThrowsError(try ReverseEngine().analyze(original: source, processed: actual, regions: [invalid]))
        let small = try EffectGroundTruth.texture(width: 16, height: 16)
        XCTAssertThrowsError(try ReverseEngine().analyze(original: source, processed: small, regions: []))
    }

    func testIndistinguishableGaussianAndAlphaRemainAmbiguous() throws {
        let source = try EffectGroundTruth.image { x, _ in
            let value = UInt8((128 + 75 * cos(Double(x) * Double.pi / 4)).rounded())
            return [value, value, value, 255]
        }
        let actual = try EffectGroundTruth.gaussian(source, radius: 1)
        let result = try analyze(source, actual, bounds: CGRect(x: 16, y: 16, width: 64, height: 48))
        XCTAssertEqual(result.conclusion, .ambiguous)
        XCTAssertTrue(result.candidates.contains { $0.supported && $0.parameters.kind == .gaussianBlur })
        XCTAssertTrue(result.candidates.contains { $0.supported && $0.parameters.kind == .alphaMask })
    }

    func testTransparencyReturnsUnknownAndNonuniformAlphaIsNotConfirmed() throws {
        let source = try EffectGroundTruth.texture()
        let transparent = try EffectGroundTruth.image { _, _ in [0, 0, 0, 128] }
        XCTAssertEqual(try analyze(source, transparent).conclusion, .unknown)
        let left = try EffectGroundTruth.overlay(source, color: [0, 0, 0], alpha: 0.2)
        let right = try EffectGroundTruth.overlay(source, color: [0, 0, 0], alpha: 0.8)
        let actual = try EffectGroundTruth.replacing(left, with: right, in: CGRect(x: 48, y: 0, width: 48, height: 80))
        let result = try analyze(source, actual)
        XCTAssertFalse(result.candidates.contains { $0.parameters.kind == .alphaMask && $0.supported })
    }
}
