import XCTest
import CoreGraphics
@testable import BlurCheck

/// Ground Truth uses explicit fixture composition, never the joint renderer.
/// Source code retained; execution follows the user's no-XCTest policy.
final class JointInferenceTests: XCTestCase {
    private func input(_ source: CGImage, _ actual: CGImage) throws -> DetectorInput {
        let selection = ManualSelection.rectangle(from: .zero, to: CGPoint(x: 1, y: 1))
        return try DetectorInput(originalImage: source, processedImage: actual,
            region: EffectRegion(bounds: CGRect(x: 0, y: 0, width: source.width, height: source.height), selection: selection))
    }

    func testKnownCompositionUsesTrueOrderedRendering() throws {
        let source = try EffectGroundTruth.texture(width: 48, height: 48)
        let blur = try EffectGroundTruth.gaussian(source, radius: 2)
        let actual = try EffectGroundTruth.overlay(blur, color: [0.1, 0.6, 0.3], alpha: 0.45)
        let context = try JointEvaluation(input: input(source, actual), configuration: JointSearchConfiguration())
        let steps = [InferredEffectStep(parameters: .gaussian(radius: 2)),
                     InferredEffectStep(parameters: .alpha(color: EffectColor(red: 0.1, green: 0.6, blue: 0.3), opacity: 0.45))]
        let fit = try XCTUnwrap(context.evaluate(steps))
        XCTAssertLessThan(fit.fit.mae, 0.003)
        XCTAssertLessThan(fit.validation.mae, 0.003)
        XCTAssertLessThan(fit.fit.combined, context.baseline.fit.combined)
    }

    func testSearchInfersBlurAndAlphaInsteadOfConcatenatingSingleFits() throws {
        let source = try EffectGroundTruth.texture(width: 48, height: 48)
        let actual = try EffectGroundTruth.overlay(EffectGroundTruth.gaussian(source, radius: 2), color: [0, 0, 0], alpha: 0.45)
        let data = try input(source, actual)
        var search = ReverseSearchConfiguration()
        search.joint.maximumDepth = 2; search.joint.maximumEvaluations = 600; search.joint.optimizationRounds = 3
        let singles = try GaussianBlurDetector(configuration: search).candidates(for: data) +
            AlphaMaskDetector(configuration: search).candidates(for: data) + SolidMaskDetector(configuration: search).candidates(for: data)
        let report = try JointInferenceEngine.infer(input: data, singles: singles, search: search)
        let best = try XCTUnwrap(report.candidates.filter(\.supported).min(by: { $0.penalizedError < $1.penalizedError }))
        XCTAssertTrue(best.steps.flatMap(\.effects).contains { $0.kind == .gaussianBlur })
        XCTAssertTrue(best.steps.flatMap(\.effects).contains { $0.kind == .alphaMask })
        XCTAssertLessThan(best.fullRegionResiduals.mae, 0.03)
        XCTAssertGreaterThan(best.minimumAblationGain, 0)
        XCTAssertGreaterThan(best.improvementOverSingle, 0.003)
        XCTAssertLessThanOrEqual(report.evaluations, 600)
    }

    func testLocalMaskAndBlurStayInOneLogicalRegion() throws {
        let source = try EffectGroundTruth.texture(width: 48, height: 48)
        let rect = CGRect(x: 12, y: 12, width: 24, height: 24)
        let masked = try EffectGroundTruth.overlay(source, color: [0, 0, 0], alpha: 1, region: rect)
        let actual = try EffectGroundTruth.gaussian(masked, radius: 1.5)
        let data = try input(source, actual)
        let context = try JointEvaluation(input: data, configuration: JointSearchConfiguration())
        let steps = [InferredEffectStep(parameters: .solid(color: EffectColor(red: 0, green: 0, blue: 0)),
            footprint: CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)), InferredEffectStep(parameters: .gaussian(radius: 1.5))]
        let fit = try XCTUnwrap(context.evaluate(steps))
        XCTAssertLessThan(fit.fit.mae, 0.003)
        XCTAssertLessThan(fit.validation.mae, 0.003)
        XCTAssertEqual(data.region.selection?.partitionMode, .whole)
        let reversed = try XCTUnwrap(context.evaluate(Array(steps.reversed())))
        XCTAssertGreaterThan(reversed.fit.mae, fit.fit.mae + 0.005)
    }

    func testJointRendererNeverCopiesTheTargetAndRepeatedEvaluationIsCached() throws {
        let source = try EffectGroundTruth.texture(width: 32, height: 32)
        let first = try EffectGroundTruth.overlay(source, color: [0, 0, 0], alpha: 0.3)
        let second = try EffectGroundTruth.overlay(source, color: [1, 1, 1], alpha: 0.8)
        let a = try JointEvaluation(input: input(source, first), configuration: JointSearchConfiguration())
        let b = try JointEvaluation(input: input(source, second), configuration: JointSearchConfiguration())
        let steps = [InferredEffectStep(parameters: .gaussian(radius: 2)),
                     InferredEffectStep(parameters: .alpha(color: EffectColor(red: 0, green: 0, blue: 0), opacity: 0.5))]
        XCTAssertEqual(try a.render(steps).rgba, try b.render(steps).rgba)
        _ = try a.evaluate(steps); let count = a.evaluations; _ = try a.evaluate(steps)
        XCTAssertEqual(a.evaluations, count)
    }

    func testOpaqueOverwriteDoesNotEstablishHiddenBlur() throws {
        let source = try EffectGroundTruth.texture(width: 32, height: 32)
        let actual = try EffectGroundTruth.overlay(source, color: [0, 0, 0], alpha: 1)
        let result = try XCTUnwrap(ReverseEngine().analyze(original: source, processed: actual,
            regions: [EffectRegion(bounds: CGRect(x: 0, y: 0, width: 32, height: 32))]).first)
        XCTAssertEqual(result.conclusion, .candidate(.solidMask))
        XCTAssertFalse(result.jointSearch?.candidates.contains(where: \.supported) ?? false)
    }

    func testJPEGCompositionReportsNonzeroResidualAndNoCalibration() throws {
        let source = try EffectGroundTruth.texture(width: 48, height: 48)
        let actual = try EffectGroundTruth.jpeg(EffectGroundTruth.overlay(EffectGroundTruth.gaussian(source, radius: 2),
            color: [0.2, 0.6, 0.3], alpha: 0.4), quality: 0.65)
        let context = try JointEvaluation(input: input(source, actual), configuration: JointSearchConfiguration())
        let fit = try XCTUnwrap(context.evaluate([InferredEffectStep(parameters: .gaussian(radius: 2)),
            InferredEffectStep(parameters: .alpha(color: EffectColor(red: 0.2, green: 0.6, blue: 0.3), opacity: 0.4))]))
        XCTAssertGreaterThan(fit.fit.mae, 0)
        XCTAssertLessThan(fit.fit.mae, 0.06)
        XCTAssertTrue(fit.validation.combined.isFinite)
    }
}
