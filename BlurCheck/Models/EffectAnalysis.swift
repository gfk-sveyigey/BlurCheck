import Foundation
import CoreGraphics

enum EffectKind: String, Codable, CaseIterable, Hashable, Sendable {
    case gaussianBlur = "Gaussian Blur"
    case solidMask = "Solid Mask"
    case alphaMask = "Alpha Mask"
    case pixelation = "Pixelation"
    case gradientBlur = "Gradient Blur"
    case gradientMask = "Gradient Mask"
    var title: String {
        switch self {
        case .gaussianBlur: return "高斯模糊"
        case .solidMask: return "纯色遮罩"
        case .alphaMask: return "半透明遮罩"
        case .pixelation: return "马赛克"
        case .gradientBlur: return "渐变模糊"
        case .gradientMask: return "渐变遮罩"
        }
    }
}

struct EffectColor: Equatable, Sendable {
    var red: Float
    var green: Float
    var blue: Float
    var components: [Float] { [red, green, blue] }
    func component(_ index: Int) -> Float {
        switch index { case 0: return red; case 1: return green; default: return blue }
    }
    var description: String {
        "颜色：红 \(Int((red * 255).rounded()))、绿 \(Int((green * 255).rounded()))、蓝 \(Int((blue * 255).rounded()))"
    }
}

enum EffectParameters: Equatable, Sendable {
    case gaussian(radius: Float)
    case solid(color: EffectColor)
    case alpha(color: EffectColor, opacity: Float)
    case pixelation(blockSize: Int, offsetX: Int, offsetY: Int)
    case gradient(GradientMaskParameters)
    case gradientBlur(GradientBlurParameters)

    var isValid: Bool {
        func validColor(_ color: EffectColor) -> Bool { color.components.allSatisfy { $0.isFinite && (0...1).contains($0) } }
        switch self {
        case let .gradientBlur(parameters): return parameters.isValid
        case let .gradient(parameters): return parameters.isValid
        case let .gaussian(radius): return radius.isFinite && radius > 0 && radius <= 512
        case let .solid(color): return validColor(color)
        case let .alpha(color, opacity): return validColor(color) && opacity.isFinite && (0...1).contains(opacity)
        case let .pixelation(size, x, y): return (2...512).contains(size) && (0..<size).contains(x) && (0..<size).contains(y)
        }
    }

    var kind: EffectKind {
        switch self {
        case .gaussian: return .gaussianBlur
        case .solid: return .solidMask
        case .alpha: return .alphaMask
        case .pixelation: return .pixelation
        case .gradientBlur: return .gradientBlur
        case .gradient: return .gradientMask
        }
    }
    var description: String {
        switch self {
        case let .gradientBlur(parameters): return parameters.description
        case let .gradient(parameters): return parameters.description
        case let .gaussian(radius): return String(format: "模糊半径 %.2f 像素", radius)
        case let .solid(color): return color.description
        case let .alpha(color, opacity): return String(format: "不透明度 %.3f%% · ", opacity * 100) + color.description
        case let .pixelation(size, x, y): return "块大小 \(size) 像素 · 网格偏移 (\(x), \(y)) · 块均值模型"
        }
    }
}

/// Model errors, not calibrated probabilities. All residuals: lower is better.
struct ModelResiduals: Sendable {
    let mae: Float
    let mse: Float
    let color: Float
    let edge: Float
    let structural: Float
    let texture: Float
    let frequency: Float
    /// Local SSIM average on the evaluated support, in [-1, 1].
    var ssim: Float { 1 - 2 * structural }
    var combined: Float {
        0.35 * mae + 0.10 * sqrt(mse) + 0.10 * color + 0.15 * edge +
        0.15 * structural + 0.075 * texture + 0.075 * frequency
    }
}

struct EffectCandidate: Identifiable, Sendable {
    let id = UUID()
    let parameters: EffectParameters
    let residuals: ModelResiduals
    let improvementOverOriginal: Float
    let evidence: [String]
    let supported: Bool
    var optimization: OptimizationTrace? = nil

    /// Engineering fit score only; no probabilistic interpretation.
    var matchScore: Double { 1 / (1 + 20 * Double(residuals.combined)) }
    func withOptimization(_ trace: OptimizationTrace?) -> EffectCandidate {
        var copy = self; copy.optimization = trace; return copy
    }
}

struct EffectRegion: Identifiable, Sendable {
    let id: UUID
    let bounds: CGRect
    let selection: ManualSelection?
    init(id: UUID = UUID(), bounds: CGRect, selection: ManualSelection? = nil) {
        self.id = id; self.bounds = bounds; self.selection = selection
    }
}

enum EffectConclusion: Equatable, Sendable {
    case candidate(EffectKind)
    case compositeCandidate
    case ambiguous
    case unknown
    var description: String {
        switch self {
        case let .candidate(kind): return "候选：" + kind.title
        case .compositeCandidate: return "候选：联合叠加模型"
        case .ambiguous: return "存在多个可行效果候选"
        case .unknown: return "暂无法确定"
        }
    }
}

struct RegionEffectAnalysis: Identifiable, Sendable {
    var id: UUID { region.id }
    let region: EffectRegion
    let conclusion: EffectConclusion
    let candidates: [EffectCandidate]
    let reason: String
    let evaluatedPixels: Int
    var detectorDiagnostics: [String] = []
    var isManualReconstructionRegion = false
    var calibration: CalibrationEstimate? = nil
    var jointSearch: JointSearchReport? = nil
}
