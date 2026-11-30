import XCTest
import CoreGraphics
@testable import BlurCheck

/// Independent endpoint-composition formula; never calls GradientEstimator or renderer.
final class GradientAndLayerTests: XCTestCase {
    private func truth(_ source: CGImage, start: [Float], end: [Float], a0: Float, a1: Float,
                       position: (Float, Float) -> Float) throws -> CGImage {
        let raw = try AnalysisRaster(image: source)
        return try EffectGroundTruth.image(width: raw.width, height: raw.height) { x, y in
            let t = min(1, max(0, position((Float(x) + 0.5) / Float(raw.width), (Float(y) + 0.5) / Float(raw.height))))
            let alpha = (1 - t) * a0 + t * a1
            let colors = (0..<3).map { c -> UInt8 in
                let overlay = (1 - t) * start[c] * a0 + t * end[c] * a1
                return UInt8(min(255, max(0, ((1 - alpha) * Float(raw.rgba[(y * raw.width + x) * 4 + c]) + overlay * 255).rounded())))
            }
            return colors + [255]
        }
    }

    private func input(_ source: CGImage, _ actual: CGImage) throws -> DetectorInput {
        try DetectorInput(originalImage: source, processedImage: actual,
            region: EffectRegion(bounds: CGRect(x: 0, y: 0, width: source.width, height: source.height),
                selection: .rectangle(from: .zero, to: CGPoint(x: 1, y: 1))))
    }

    func testLinearGradientParametersFromKnownData() throws {
        let source = try EffectGroundTruth.texture(width: 64, height: 64)
        for angle in [Float(0), Float.pi / 4, Float.pi / 2] {
            let dx = cos(angle), dy = sin(angle)
            let actual = try truth(source, start: [0.1, 0.6, 0.2], end: [0.8, 0.2, 0.4], a0: 0.2, a1: 0.75) { x, y in
                (x * dx + y * dy) / (dx + dy)
            }
            let candidates = try GradientMaskDetector().candidates(for: input(source, actual))
            let best = try XCTUnwrap(candidates.first(where: \.supported))
            guard case let .gradient(parameters) = best.parameters,
                  case let .linear(estimateAngle, _, _) = parameters.geometry else { return XCTFail("Expected linear gradient") }
            XCTAssertEqual(estimateAngle, angle, accuracy: .pi / 24)
            XCTAssertEqual(parameters.startOpacity, 0.2, accuracy: 0.04)
            XCTAssertEqual(parameters.endOpacity, 0.75, accuracy: 0.04)
            XCTAssertLessThan(best.residuals.mae, 0.01)
        }
    }

    func testRadialGradientEstimation() throws {
        let source = try EffectGroundTruth.texture(width: 64, height: 64)
        let actual = try truth(source, start: [0.1, 0.2, 0.7], end: [0.8, 0.6, 0.1], a0: 0.15, a1: 0.8) { x, y in
            sqrt((x - 0.5) * (x - 0.5) + (y - 0.5) * (y - 0.5)) / 0.75
        }
        let best = try XCTUnwrap(GradientMaskDetector().candidates(for: input(source, actual)).first(where: \.supported))
        guard case let .gradient(parameters) = best.parameters,
              case let .radial(center, radius) = parameters.geometry else { return XCTFail("Expected radial gradient") }
        XCTAssertEqual(center.x, 0.5, accuracy: 0.1); XCTAssertEqual(center.y, 0.5, accuracy: 0.1)
        XCTAssertEqual(radius, 0.75, accuracy: 0.15)
        XCTAssertLessThan(best.residuals.mae, 0.02)
    }

    func testTransparentEndpointAndGradientReconstruction() throws {
        let source = try EffectGroundTruth.texture(width: 48, height: 48)
        let actual = try truth(source, start: [1, 0, 0], end: [0, 0, 0], a0: 0, a1: 0.8) { x, _ in x }
        let parameters = GradientMaskParameters(geometry: .linear(angle: 0, start: 0, end: 1),
            startColor: EffectColor(red: 1, green: 0, blue: 0), endColor: EffectColor(red: 0, green: 0, blue: 0), startOpacity: 0, endOpacity: 0.8)
        let result = try ReconstructionEngine.reconstruct(original: source, actual: actual,
            layers: [ReconstructionLayer(region: try input(source, actual).region, steps: [.gradient(parameters)])])
        XCTAssertLessThan(result.metrics.mae, 0.002)
        XCTAssertTrue(parameters.description.contains("不可可靠辨识"))
    }

    func testOneLayerContainsBlurAndGradientWithGroupOpacity() throws {
        let source = try EffectGroundTruth.texture(width: 48, height: 48)
        let blurred = try EffectGroundTruth.gaussian(source, radius: 2)
        let processed = try truth(blurred, start: [0, 0, 0], end: [0.2, 0.6, 0.3], a0: 0.1, a1: 0.7) { x, _ in x }
        let originalBytes = try AnalysisRaster(image: source), processedBytes = try AnalysisRaster(image: processed)
        let actual = try EffectGroundTruth.image(width: 48, height: 48) { x, y in
            let i = (y * 48 + x) * 4
            return (0..<3).map { c in UInt8((0.4 * Float(originalBytes.rgba[i + c]) + 0.6 * Float(processedBytes.rgba[i + c])).rounded()) } + [255]
        }
        let gradient = GradientMaskParameters(geometry: .linear(angle: 0, start: 0, end: 1), startColor: EffectColor(red: 0, green: 0, blue: 0),
            endColor: EffectColor(red: 0.2, green: 0.6, blue: 0.3), startOpacity: 0.1, endOpacity: 0.7)
        var layer = InferredEffectStep(parameters: .gaussian(radius: 2), additionalEffects: [.gradient(gradient)])
        layer.opacity = 0.6
        let data = try input(source, actual)
        let context = try JointEvaluation(input: data, configuration: JointSearchConfiguration())
        let fit = try XCTUnwrap(context.evaluate([layer]))
        XCTAssertEqual(fit.steps.count, 1); XCTAssertEqual(fit.steps[0].effects.count, 2)
        XCTAssertLessThan(fit.fit.mae, 0.003); XCTAssertLessThan(fit.validation.mae, 0.003)
    }

    func testLayerBoundaryChangesOutputWhenGroupOpacityIsNotOne() throws {
        let source = try EffectGroundTruth.texture(width: 32, height: 32)
        let region = EffectRegion(bounds: CGRect(x: 0, y: 0, width: 32, height: 32))
        let black = EffectParameters.solid(color: EffectColor(red: 0, green: 0, blue: 0))
        let white = EffectParameters.alpha(color: EffectColor(red: 1, green: 1, blue: 1), opacity: 0.5)
        let grouped = try ReconstructionEngine.render(original: source, layers: [ReconstructionLayer(region: region, steps: [black, white], opacity: 0.5)])
        let separate = try ReconstructionEngine.render(original: source, layers: [ReconstructionLayer(region: region, steps: [black], opacity: 0.5), ReconstructionLayer(region: region, steps: [white])])
        XCTAssertNotEqual(try AnalysisRaster(image: grouped).rgba, try AnalysisRaster(image: separate).rgba)
    }

    func testUniformMaskDoesNotBecomeSupportedGradient() throws {
        let source = try EffectGroundTruth.texture(width: 48, height: 48)
        let actual = try EffectGroundTruth.overlay(source, color: [0.2, 0.6, 0.3], alpha: 0.5)
        XCTAssertFalse(try GradientMaskDetector().candidates(for: input(source, actual)).contains(where: \.supported))
    }

    func testJointSearchIncludesMultipleEffectsInALayer() throws {
        let source = try EffectGroundTruth.texture(width: 48, height: 48)
        let actual = try truth(EffectGroundTruth.gaussian(source, radius: 2), start: [0, 0, 0], end: [0.2, 0.6, 0.3], a0: 0.15, a1: 0.75) { x, _ in x }
        let data = try input(source, actual)
        var search = ReverseSearchConfiguration(); search.joint.maximumDepth = 1; search.joint.maximumTotalEffects = 3
        let singles = try GradientMaskDetector(configuration: search).candidates(for: data) + GaussianBlurDetector(configuration: search).candidates(for: data)
        let report = try JointInferenceEngine.infer(input: data, singles: singles, search: search)
        XCTAssertTrue(report.candidates.contains { $0.steps.contains { $0.effects.count > 1 } })
        XCTAssertLessThanOrEqual(report.evaluations, search.joint.maximumEvaluations)
    }

    func testInvalidGradientGeometryIsRejected() throws {
        let source = try EffectGroundTruth.texture(width: 32, height: 32)
        let bad = GradientMaskParameters(geometry: .linear(angle: 0, start: 0.8, end: 0.2), startColor: EffectColor(red: 0, green: 0, blue: 0),
            endColor: EffectColor(red: 1, green: 1, blue: 1), startOpacity: 0.2, endOpacity: 0.8)
        XCTAssertFalse(bad.isValid)
        XCTAssertThrowsError(try EffectRenderer.render(source: source, bounds: CGRect(x: 0, y: 0, width: 32, height: 32), parameters: .gradient(bad)))
    }
}
