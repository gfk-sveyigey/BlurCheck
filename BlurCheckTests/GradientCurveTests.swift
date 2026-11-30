import XCTest
@testable import BlurCheck

final class GradientCurveTests: XCTestCase {
    func testCurvesPreserveEndpointsAndAreMonotone() {
        for kind in GradientCurveKind.allCases {
            for exponent in [Float(0.1), 0.5, 2, 10] {
                let curve = GradientCurve(kind: kind, exponent: exponent)
                XCTAssertTrue(curve.isValid)
                XCTAssertEqual(curve.value(at: 0), 0)
                XCTAssertEqual(curve.value(at: 1), 1)
                var last: Float = 0
                for index in 0...100 {
                    let value = curve.value(at: Float(index) / 100)
                    XCTAssertTrue(value.isFinite)
                    XCTAssertGreaterThanOrEqual(value, last)
                    last = value
                }
            }
        }
    }
    func testNonlinearRadiusFieldUsesCurveExactlyOnce() {
        let parameters = GradientBlurParameters(geometry: .linear(angle: 0, start: 0, end: 1),
            startRadius: 2, endRadius: 10, curve: GradientCurve(kind: .easeIn))
        XCTAssertEqual(parameters.radius(at: 0.5), 4, accuracy: 0.00001)
    }
    func testMaskUsesSameCurveForPremultipliedColorAndAlpha() {
        let parameters = GradientMaskParameters(geometry: .linear(angle: 0, start: 0, end: 1),
            startColor: EffectColor(red: 0, green: 0, blue: 0),
            endColor: EffectColor(red: 1, green: 1, blue: 1),
            startOpacity: 0, endOpacity: 1, curve: GradientCurve(kind: .easeIn))
        // t=.5 -> .25; source*(1-alpha)+premultipliedOverlay = .4*.75+.25.
        XCTAssertEqual(parameters.composite(source: 0.4, channel: 0, position: 0.5), 0.55, accuracy: 0.00001)
    }
    func testInvalidCurveRejectedByBothModels() {
        let curve = GradientCurve(kind: .power, exponent: .nan)
        XCTAssertFalse(GradientBlurParameters(geometry: .linear(angle: 0, start: 0, end: 1),
            startRadius: 0, endRadius: 10, curve: curve).isValid)
        XCTAssertFalse(curve.isValid)
    }
}
