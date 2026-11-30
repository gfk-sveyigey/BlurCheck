import SwiftUI

struct ReconstructionPreview: View {
    let original: ImportedImage
    let actual: ImportedImage
    let result: ReconstructionResult?
    let mode: Int
    @State private var saving = false
    @State private var saveMessage: String?
    @State private var showSaveMessage = false
    @State private var residualMethod = ResidualMethod.rgbaMAE

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let result {
                Text(title).font(.headline)
                if mode == 3 {
                    ResidualMapView(original: original.normalizedImage, actual: actual.normalizedImage, result: result, method: $residualMethod)
                        .id(ObjectIdentifier(result.image))
                } else if mode == 2 {
                    Image(decorative: result.image, scale: 1).resizable().scaledToFit()
                        .accessibilityLabel("重建图，长按可保存到相册")
                        .contextMenu {
                            Button("保存重建图到相册", systemImage: "square.and.arrow.down") { saveImage(result.image) }
                                .disabled(saving)
                        }
                        .accessibilityAction(named: "保存重建图到相册") { saveImage(result.image) }
                    if saving { ProgressView("正在保存重建图…") }
                } else {
                    Image(decorative: image(result), scale: 1).resizable().scaledToFit().accessibilityLabel(title)
                }
                Text(String(format: "重建 平均绝对误差 %.5f · 均方误差 %.6f · 结构相似度 %.5f · 边缘残差 %.5f",
                    result.metrics.mae, result.metrics.mse, result.metrics.ssim, result.metrics.edge))
                    .font(.caption.monospacedDigit())
                Text(String(format: "原图基线 平均绝对误差 %.5f · 结构相似度 %.5f；透明通道平均绝对误差 %.5f",
                    result.baselineMetrics.mae, result.baselineMetrics.ssim, result.alphaMAE))
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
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
        .alert("保存重建图", isPresented: $showSaveMessage) {
            Button("好", role: .cancel) { }
        } message: { Text(saveMessage ?? "") }
    }

    private func saveImage(_ image: CGImage) {
        guard !saving else { return }
        saving = true
        Task { @MainActor in
            defer { saving = false }
            do {
                try await ReconstructionPhotoSaver.save(image)
                saveMessage = "重建图已保存到相册。"
            } catch { saveMessage = error.localizedDescription }
            showSaveMessage = true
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
