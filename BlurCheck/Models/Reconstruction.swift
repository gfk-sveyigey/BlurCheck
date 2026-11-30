import Foundation
import CoreGraphics

/// Explicit order matters: later regions and later steps operate on prior output.
struct ReconstructionLayer: Identifiable, Sendable {
    let id: UUID
    let region: EffectRegion
    var steps: [EffectParameters]
    var opacity: Float
    init(id: UUID = UUID(), region: EffectRegion, steps: [EffectParameters], opacity: Float = 1) {
        self.id = id; self.region = region; self.steps = steps; self.opacity = opacity
    }
}

struct ReconstructionResult: Sendable {
    let image: CGImage
    let residual: DifferenceMap // RGBA MAE, raw fixed [0,1] scale.
    let residualImage: CGImage
    let metrics: ModelResiduals // RGB metrics; alpha residual separately reported.
    let alphaMAE: Float
    let baselineMetrics: ModelResiduals
    let layers: [ReconstructionLayer]
}

enum ReconstructionError: LocalizedError {
    case invalidParameters, invalidRegion, unsupportedTransparency
    var errorDescription: String? {
        switch self {
        case .invalidParameters: return "效果参数无效，请检查半径、颜色、不透明度或像素网格。"
        case .invalidRegion: return "重建区域必须处于图片内部，且具有有效面积。"
        case .unsupportedTransparency: return "当前效果重建仅支持不透明彩色图像，无法确定透明输入的原始合成方式。"
        }
    }
}
