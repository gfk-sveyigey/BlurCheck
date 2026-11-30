import SwiftUI

struct ReconstructionPreview: View {
    let original: ImportedImage
    let actual: ImportedImage
    let result: ReconstructionResult?
    let mode: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let result {
                Text(title).font(.headline)
                if mode == 3 {
                    ResidualInspectionImage(original: original.normalizedImage, actual: actual.normalizedImage, result: result)
                } else {
                    Image(decorative: image(result), scale: 1).resizable().scaledToFit().accessibilityLabel(title)
                }
                Text(String(format: "重建 平均绝对误差 %.5f · 均方误差 %.6f · 结构相似度 %.5f · 边缘残差 %.5f",
                    result.metrics.mae, result.metrics.mse, result.metrics.ssim, result.metrics.edge))
                    .font(.caption.monospacedDigit())
                Text(String(format: "原图基线 平均绝对误差 %.5f · 结构相似度 %.5f；透明通道平均绝对误差 %.5f",
                    result.baselineMetrics.mae, result.baselineMetrics.ssim, result.alphaMAE))
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                if mode == 3 {
                    Text("颜色与透明度平均绝对误差 固定色标：黑色零差异，红→黄→白表示更大差异，不自动放大。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text("指标覆盖整张图片；可随时打开图片对比检查局部差别。").font(.caption).foregroundStyle(.secondary)
            } else {
                Text(title).font(.headline)
                if mode == 0 || mode == 1 {
                    Image(decorative: mode == 0 ? original.normalizedImage : actual.normalizedImage, scale: 1)
                        .resizable().scaledToFit().accessibilityLabel(title)
                } else {
                    ContentUnavailableView(mode == 2 ? "尚未生成重建图" : "尚未生成残差图",
                        systemImage: "photo",
                        description: Text("进入页面或修改方案后会自动生成；若已取消，可修改方案以重新生成。"))
                }
            }
        }
    }

    private var title: String {
        switch mode {
        case 0: return "原图"
        case 1: return "实际处理图"
        case 2: return "重建图"
        default: return "残差图"
        }
    }
    private func image(_ result: ReconstructionResult) -> CGImage {
        switch mode {
        case 0: return original.normalizedImage
        case 1: return actual.normalizedImage
        case 2: return result.image
        default: return result.residualImage
        }
    }
}
