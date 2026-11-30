import XCTest
import CoreGraphics
@testable import BlurCheck

/// Regression sources retained, deliberately not executed under current policy.
final class ReverseRefactorTests: XCTestCase {
    private func input(_ source: CGImage, _ actual: CGImage) throws -> DetectorInput {
        try DetectorInput(originalImage: source, processedImage: actual,
            region: EffectRegion(bounds: CGRect(x: 0, y: 0, width: source.width, height: source.height)))
    }
    func testAutomaticScopeDoesNotDeleteUnchangedPixels() throws {
        let source = try EffectGroundTruth.texture(width: 48, height: 40)
        let data = try input(source, source)
        XCTAssertEqual(data.sampleCount, 48 * 40)
        XCTAssertTrue(data.support.allSatisfy { $0 })
        XCTAssertEqual(data.observed.rgba, data.processed.rgba)
    }
    func testGaussianCandidateIndependentOfSolidSwitch() throws {
        let source = try EffectGroundTruth.texture(width: 64, height: 64)
        let actual = try EffectGroundTruth.gaussian(source, radius: 4)
        let data = try input(source, actual)
        var onlyBlur = ReverseSearchConfiguration(); onlyBlur.enabledEffects = [.gaussianBlur]
        let a = try XCTUnwrap(GaussianBlurDetector(configuration: onlyBlur).candidates(for: data).first)
        let b = try XCTUnwrap(GaussianBlurDetector().candidates(for: data).first)
        XCTAssertEqual(a.parameters, b.parameters)
        XCTAssertEqual(a.supported, b.supported)
        guard case let .gaussian(radius) = a.parameters else { return XCTFail("Expected Gaussian") }
        XCTAssertEqual(radius, 4, accuracy: 0.75)
    }
    func testJointEvaluatorRejectsDisabledEffect() throws {
        let source = try EffectGroundTruth.texture(width: 48, height: 40)
        let actual = try EffectGroundTruth.gaussian(source, radius: 3)
        let context = try JointEvaluation(input: input(source, actual), configuration: JointSearchConfiguration(), enabledEffects: [.gaussianBlur])
        let forbidden = try context.evaluate([InferredEffectStep(parameters: .solid(color: EffectColor(red: 0, green: 0, blue: 0)))])
        XCTAssertNil(forbidden)
        XCTAssertEqual(context.evaluations, 0)
    }
    func testRadiusFieldFitUsesObservedLocalScales() throws {
        var samples = [LocalBlurEstimate]()
        for y in 0..<6 { for x in 0..<6 {
            let nx = (Float(x) + 0.5) / 6
            samples.append(LocalBlurEstimate(x: nx, y: (Float(y) + 0.5) / 6, radius: 2 + 10 * nx, weight: 1, error: 0))
        } }
        let profile = BlurScaleProfile(samples: samples, uniformRadii: [6], evaluatedScales: 10)
        let result = try XCTUnwrap(BlurFieldEstimator.proposals(profile: profile, width: 96, height: 96, maximum: 64).first)
        let coordinate = result.geometry.prepared(width: 96, height: 96)
        for point in [Float(0.1), 0.5, 0.9] {
            XCTAssertEqual(result.radius(at: coordinate.value(x: point, y: 0.5)), 2 + 10 * point, accuracy: 0.1)
        }
    }
    func testConstantRadiusFieldDoesNotProposeGradient() {
        let samples = (0..<36).map { i in LocalBlurEstimate(x: (Float(i % 6) + 0.5) / 6,
            y: (Float(i / 6) + 0.5) / 6, radius: 4, weight: 1, error: 0) }
        XCTAssertTrue(BlurFieldEstimator.proposals(profile: BlurScaleProfile(samples: samples, uniformRadii: [4], evaluatedScales: 10), width: 96, height: 96, maximum: 64).isEmpty)
    }
    func testOpaqueMaskDoesNotCreateLocalBlurEvidence() throws {
        let source = try EffectGroundTruth.texture(width: 64, height: 64)
        let actual = try EffectGroundTruth.overlay(source, color: [0, 0, 0], alpha: 1)
        let profile = try BlurScaleProfile.estimate(input: input(source, actual), limits: 0.25...64)
        XCTAssertTrue(profile.samples.isEmpty)
    }
}
