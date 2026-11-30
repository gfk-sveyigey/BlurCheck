import Foundation

struct CalibrationRecord: Codable, Sendable {
    let sourceImageID: String
    let predictedKind: EffectKind
    let matchScore: Double
    let correct: Bool

    /// Labels come from known parameters, never from the model's own score.
    static func measured(result: RegionEffectAnalysis, truth: EffectParameters, sourceImageID: String) -> CalibrationRecord? {
        guard case let .candidate(kind) = result.conclusion,
              let best = result.candidates.first(where: { $0.supported && $0.parameters.kind == kind }) else { return nil }
        return CalibrationRecord(sourceImageID: sourceImageID, predictedKind: kind,
            matchScore: best.matchScore, correct: matches(best.parameters, truth))
    }

    private static func matches(_ estimate: EffectParameters, _ truth: EffectParameters) -> Bool {
        switch (estimate, truth) {
        case let (.gaussian(a), .gaussian(b)): return abs(a - b) <= max(0.5, b * 0.15)
        case let (.pixelation(size, x, y), .pixelation(expectedSize, ex, ey)):
            return size == expectedSize && x == ex && y == ey
        case let (.gradientBlur(a), .gradientBlur(b)):
            return curveMatches(a.curve, b.curve) && geometryMatches(a.geometry, b.geometry) && abs(a.startRadius - b.startRadius) <= max(0.5, b.startRadius * 0.15) && abs(a.endRadius - b.endRadius) <= max(0.5, b.endRadius * 0.15)
        case let (.gradient(a), .gradient(b)):
            return curveMatches(a.curve, b.curve) && geometryMatches(a.geometry, b.geometry) && abs(a.startOpacity - b.startOpacity) <= 0.04 && abs(a.endOpacity - b.endOpacity) <= 0.04 &&
                (b.startOpacity < 0.01 || colorMatches(a.startColor, b.startColor)) && (b.endOpacity < 0.01 || colorMatches(a.endColor, b.endColor))
        case let (.solid(a), .solid(b)): return colorMatches(a, b)
        case let (.alpha(a, alpha), .alpha(b, expected)): return colorMatches(a, b) && abs(alpha - expected) <= 0.04
        default: return false
        }
    }
    private static func curveMatches(_ a: GradientCurve, _ b: GradientCurve) -> Bool {
        (0...20).allSatisfy { abs(a.value(at: Float($0) / 20) - b.value(at: Float($0) / 20)) <= 0.04 }
    }
    private static func geometryMatches(_ a: GradientGeometry, _ b: GradientGeometry) -> Bool {
        switch (a, b) {
        case let (.linear(angleA, startA, endA), .linear(angleB, startB, endB)):
            return abs(angleA - angleB) <= .pi / 36 && abs(startA - startB) <= 0.05 && abs(endA - endB) <= 0.05
        case let (.radial(centerA, radiusA), .radial(centerB, radiusB)):
            return hypot(Double(centerA.x - centerB.x), Double(centerA.y - centerB.y)) <= 0.05 && abs(radiusA - radiusB) <= max(0.05, radiusB * 0.1)
        default: return false
        }
    }

    private static func colorMatches(_ a: EffectColor, _ b: EffectColor) -> Bool {
        zip(a.components, b.components).allSatisfy { abs($0 - $1) <= 0.04 }
    }
}

struct CalibrationConfiguration: Sendable {
    var binCount = 5
    var minimumSamplesPerBin = 20
    var minimumValidationPerKind = 30
    var minimumValidationCoverage = 0.8
    var maximumExpectedCalibrationError = 0.12
}

struct CalibrationEstimate: Codable, Sendable {
    let empiricalAccuracy: Double
    let lower95: Double
    let upper95: Double
    let independentImageCount: Int
    let heldOutImageCount: Int
    let heldOutBrierScore: Double
    let heldOutCalibrationError: Double
    let datasetID: String
    let domain: String
    /// A bin-level estimate conditional on this dataset/domain; not an individual guarantee.
}

struct CalibrationBin: Codable, Sendable {
    var cells: [Int]
    var count: Int
    var correct: Int
    var minimumScore: Double
    var maximumScore: Double
    var accuracy: Double { Double(correct) / Double(max(1, count)) }
}

struct CalibrationValidation: Codable, Sendable {
    let kind: EffectKind
    let count: Int
    let coverage: Double
    let brierScore: Double
    let expectedCalibrationError: Double
    let accepted: Bool
}

enum CalibrationError: Error {
    case invalidConfiguration, invalidRecords, duplicateOrLeakedSourceImages, missingMetadata
}
