import XCTest
import CoreGraphics
@testable import BlurCheck

final class ConfidenceCalibrationTests: XCTestCase {
    private let signature = ReverseSearchConfiguration().signature
    private func records(prefix: String, fraction: Int = 8) -> [CalibrationRecord] {
        (0..<40).map { index in
            CalibrationRecord(sourceImageID: "\(prefix)-\(index)", predictedKind: .alphaMask,
                              matchScore: 0.8, correct: index % 10 < fraction)
        }
    }

    func testEmpiricalEstimateWilsonAndDisjointValidation() throws {
        let model = try ConfidenceCalibrator.fit(training: records(prefix: "fit"), validation: records(prefix: "heldout"),
            datasetID: "unit-fixture", domain: "synthetic-unit-only", engineSignature: signature)
        let estimate = try XCTUnwrap(model.estimate(kind: .alphaMask, matchScore: 0.8,
            engineSignature: signature, verifiedDomain: "synthetic-unit-only"))
        XCTAssertEqual(estimate.empiricalAccuracy, 0.8, accuracy: 0.00001)
        XCTAssertLessThan(estimate.lower95, 0.8); XCTAssertGreaterThan(estimate.upper95, 0.8)
        XCTAssertEqual(estimate.independentImageCount, 40)
        XCTAssertEqual(estimate.heldOutBrierScore, 0.16, accuracy: 0.00001)
        XCTAssertEqual(estimate.heldOutCalibrationError, 0, accuracy: 0.00001)
        let data = try JSONEncoder().encode(model)
        XCTAssertEqual(try JSONDecoder().decode(CalibrationModel.self, from: data).datasetID, "unit-fixture")
    }

    func testNoProbabilityWithoutApplicableValidation() throws {
        let model = try ConfidenceCalibrator.fit(training: records(prefix: "fit"), validation: records(prefix: "heldout", fraction: 2),
            datasetID: "shifted", domain: "test", engineSignature: signature)
        XCTAssertNil(model.estimate(kind: .alphaMask, matchScore: 0.8, engineSignature: signature, verifiedDomain: "test"))
        let passing = try ConfidenceCalibrator.fit(training: records(prefix: "fit"), validation: records(prefix: "heldout"),
            datasetID: "passing", domain: "test", engineSignature: signature)
        XCTAssertNil(passing.estimate(kind: .alphaMask, matchScore: 0.8, engineSignature: signature, verifiedDomain: nil))
        XCTAssertNil(passing.estimate(kind: .alphaMask, matchScore: 0.8, engineSignature: "changed", verifiedDomain: "test"))
        XCTAssertNil(passing.estimate(kind: .alphaMask, matchScore: 0.99, engineSignature: signature, verifiedDomain: "test"))
        XCTAssertNil(passing.estimate(kind: .solidMask, matchScore: 0.8, engineSignature: signature, verifiedDomain: "test"))
    }

    func testLeakageSparseBinsAndInvalidRecordsRejected() throws {
        XCTAssertThrowsError(try ConfidenceCalibrator.fit(training: records(prefix: "same"), validation: records(prefix: "same"),
            datasetID: "leak", domain: "test", engineSignature: signature))
        let small = Array(records(prefix: "fit").prefix(2))
        let model = try ConfidenceCalibrator.fit(training: small, validation: records(prefix: "heldout"),
            datasetID: "sparse", domain: "test", engineSignature: signature)
        XCTAssertNil(model.estimate(kind: .alphaMask, matchScore: 0.8, engineSignature: signature, verifiedDomain: "test"))
        let invalid = CalibrationRecord(sourceImageID: "invalid", predictedKind: .solidMask, matchScore: .nan, correct: true)
        XCTAssertThrowsError(try ConfidenceCalibrator.fit(training: [invalid], validation: [], datasetID: "bad", domain: "test", engineSignature: signature))
    }

    func testRecordsComeFromMeasuredDetectorOutput() throws {
        let source = try EffectGroundTruth.texture(width: 48, height: 48)
        let color = EffectColor(red: 0.1, green: 0.6, blue: 0.3)
        let actual = try EffectGroundTruth.overlay(source, color: color.components, alpha: 0.45)
        let result = try XCTUnwrap(ReverseEngine().analyze(original: source, processed: actual,
            regions: [EffectRegion(bounds: CGRect(x: 0, y: 0, width: 48, height: 48))]).first)
        let record = try XCTUnwrap(CalibrationRecord.measured(result: result,
            truth: .alpha(color: color, opacity: 0.45), sourceImageID: "actual-generated-source"))
        XCTAssertTrue(record.correct)
        XCTAssertEqual(record.predictedKind, .alphaMask)
        XCTAssertNil(result.calibration) // No model or verified domain was supplied.
        let model = try ConfidenceCalibrator.fit(training: [record], validation: [],
            datasetID: "measured-but-insufficient", domain: "synthetic", engineSignature: signature)
        XCTAssertNil(model.estimate(kind: record.predictedKind, matchScore: record.matchScore,
            engineSignature: signature, verifiedDomain: "synthetic"))
    }

    func testMonotonicPoolingAndWilsonExtremeOutcomes() throws {
        let train = (0..<80).map { index in
            CalibrationRecord(sourceImageID: "train-\(index)", predictedKind: .solidMask,
                matchScore: index < 40 ? 0.3 : 0.7, correct: index < 40 ? index % 10 < 8 : index % 10 < 2)
        }
        let validation = (0..<40).map { index in
            CalibrationRecord(sourceImageID: "heldout-\(index)", predictedKind: .solidMask,
                matchScore: index < 20 ? 0.3 : 0.7, correct: index % 2 == 0)
        }
        let model = try ConfidenceCalibrator.fit(training: train, validation: validation, datasetID: "pool", domain: "test", engineSignature: signature)
        let a = try XCTUnwrap(model.estimate(kind: .solidMask, matchScore: 0.3, engineSignature: signature, verifiedDomain: "test"))
        let b = try XCTUnwrap(model.estimate(kind: .solidMask, matchScore: 0.7, engineSignature: signature, verifiedDomain: "test"))
        XCTAssertEqual(a.empiricalAccuracy, 0.5); XCTAssertEqual(b.empiricalAccuracy, 0.5)
        XCTAssertLessThan(ConfidenceCalibrator.wilson(correct: 40, count: 40).lowerBound, 1)
        XCTAssertGreaterThan(ConfidenceCalibrator.wilson(correct: 0, count: 40).upperBound, 0)
    }
}
