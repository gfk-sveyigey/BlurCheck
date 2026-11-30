import Foundation

/// Controls only pre-analysis suppression. Identifiability and model evidence
/// checks still apply; inclusion is never a promise of successful recognition.
enum SmallDifferencePolicy: String, Equatable, Sendable {
    case ignore
    case include

    var ignoresSmallDifferences: Bool { self == .ignore }
    var channelThreshold: Float { self == .ignore ? 0.015 : 0 }
    var meanDifferenceThreshold: Float { self == .ignore ? 0.008 : 0 }
    var status: String { self == .ignore ? "忽略微小差异" : "保留微小差异" }
}
