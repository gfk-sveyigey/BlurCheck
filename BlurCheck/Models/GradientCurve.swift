import Foundation

enum GradientCurveKind: String, CaseIterable, Identifiable, Sendable {
    case linear, easeIn, easeOut, smooth, power
    var id: String { rawValue }
    var title: String {
        switch self {
        case .linear: return "线性"
        case .easeIn: return "缓入"
        case .easeOut: return "缓出"
        case .smooth: return "平滑缓入缓出"
        case .power: return "自定义幂曲线"
        }
    }
}

/// Maps geometric position to interpolation progress, shared by masks and radius
/// fields. Every curve preserves endpoints and is monotone on [0,1].
struct GradientCurve: Equatable, Sendable {
    var kind: GradientCurveKind = .linear
    var exponent: Float = 2
    var isValid: Bool { exponent.isFinite && (0.1...10).contains(exponent) }
    func value(at position: Float) -> Float {
        let t = min(1, max(0, position))
        switch kind {
        case .linear: return t
        case .easeIn: return t * t
        case .easeOut: return 1 - (1 - t) * (1 - t)
        case .smooth: return t * t * (3 - 2 * t)
        case .power: return pow(t, exponent)
        }
    }
    var description: String {
        kind == .power ? String(format: "幂曲线，指数 %.3f", exponent) : kind.title
    }
    static var searchSeeds: [GradientCurve] {
        [GradientCurve(), GradientCurve(kind: .easeIn), GradientCurve(kind: .easeOut),
         GradientCurve(kind: .smooth), GradientCurve(kind: .power, exponent: 0.5)]
    }
}
