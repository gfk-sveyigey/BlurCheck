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
                Image(decorative: image(result), scale: 1).resizable().scaledToFit().accessibilityLabel(title)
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
                Text("实际处理图 · 重建前参考").font(.headline)
                Image(decorative: actual.normalizedImage, scale: 1).resizable().scaledToFit().accessibilityLabel("实际处理图，尚未生成重建")
                Text("确认下方方案后，从右上角生成重建；这里暂时显示实际处理图。").font(.caption).foregroundStyle(.secondary)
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
