import SwiftUI
import UIKit

struct ReconstructionView: View {
    @Environment(\.scenePhase) private var scenePhase
    let original: ImportedImage
    let actual: ImportedImage
    let analyses: [RegionEffectAnalysis]
    @State private var recipes: [UUID: [EffectParameters]] = [:]
    @State private var initialized = false
    @State private var imageMode = 0
    @StateObject private var model = ReconstructionModel()

    private var layers: [ReconstructionLayer] {
        analyses.compactMap { analysis in
            let steps = recipes[analysis.id] ?? []
            return steps.isEmpty ? nil : ReconstructionLayer(id: analysis.id, region: analysis.region, steps: steps)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("重建接近 Actual 只说明该模型能解释当前图片，不代表原始处理流程被唯一还原。")
                    .font(.callout).foregroundStyle(.secondary)
                Text("区域按列表顺序执行；重叠部分会继续处理前一区域的输出。每个区域内的步骤从上到下执行。")
                    .font(.caption)
                ForEach(Array(analyses.enumerated()), id: \.element.id) { index, analysis in
                    VStack(alignment: .leading, spacing: 8) {
                        Text("区域 \(index + 1) · \(analysis.conclusion.description)").font(.headline)
                        let steps = recipes[analysis.id] ?? []
                        ForEach(Array(steps.enumerated()), id: \.offset) { stepIndex, step in
                            HStack(alignment: .top) {
                                Text("\(stepIndex + 1). \(step.kind.rawValue) · \(step.description)").font(.caption)
                                Spacer()
                                if stepIndex > 0 {
                                    Button("上移") { var values = steps; values.swapAt(stepIndex, stepIndex - 1); recipes[analysis.id] = values }
                                }
                                Button("移除", role: .destructive) { var values = steps; values.remove(at: stepIndex); recipes[analysis.id] = values }
                            }
                        }
                        if steps.isEmpty { Text("跳过此区域，保留原图。").font(.caption).foregroundStyle(.secondary) }
                        Menu("添加候选步骤") {
                            ForEach(analysis.candidates) { candidate in
                                Button(candidate.parameters.kind.rawValue + " · " + candidate.parameters.description + (candidate.supported ? "" : "（未通过模型检查）")) {
                                    recipes[analysis.id, default: []].append(candidate.parameters)
                                }
                            }
                        }.disabled(analysis.candidates.isEmpty)
                    }.padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                }.disabled(model.running)
                Text("组合仅按选定顺序模拟；参数来自单效果拟合，尚未对组合进行联合优化。")
                    .font(.caption).foregroundStyle(.secondary)
                Button("生成重建与残差") {
                    let plan = layers
                    Task { await model.run(original: original.normalizedImage, actual: actual.normalizedImage, layers: plan) }
                }.buttonStyle(.borderedProminent).disabled(model.running)
                if model.running {
                    ProgressView("正在全分辨率重建和评价…")
                    Button("取消重建", role: .cancel) { model.cancel() }
                }
                if let error = model.error { Text(error).foregroundStyle(.red) }
                if let result = model.result {
                    Picker("图片", selection: $imageMode) {
                        Text("Original").tag(0)
                        Text("Actual").tag(1)
                        Text("重建").tag(2)
                        Text("残差").tag(3)
                    }.pickerStyle(.segmented)
                    Image(decorative: displayImage(result), scale: 1).resizable().scaledToFit()
                        .accessibilityLabel(["Original", "Actual Processed", "Reconstructed", "Residual"][imageMode])
                    Text("残差固定 [0,1] RGBA MAE 色标：黑色零差异，红→黄→白为更大差异，不自动放大。")
                        .font(.caption)
                    Text(String(format: "重建 RGB MAE %.5f · MSE %.6f · SSIM %.5f · 边缘残差 %.5f",
                        result.metrics.mae, result.metrics.mse, result.metrics.ssim, result.metrics.edge))
                    Text(String(format: "原图基线 MAE %.5f · SSIM %.5f；Alpha MAE %.5f",
                        result.baselineMetrics.mae, result.baselineMetrics.ssim, result.alphaMAE))
                    Text("评价覆盖整张图片，包含未处理区域；局部拟合误差与全图误差可能不同。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }.padding()
        }
        .navigationTitle("效果重建").navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard !initialized else { return }
            for layer in ReconstructionEngine.suggestedLayers(from: analyses) { recipes[layer.region.id] = layer.steps }
            initialized = true
        }
        .onChange(of: recipes) { _, _ in model.invalidate() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in model.cancel() }
        .onChange(of: scenePhase) { _, phase in if phase != .active { model.cancel() } }
        .onDisappear { model.invalidate() }
    }

    private func displayImage(_ result: ReconstructionResult) -> CGImage {
        switch imageMode {
        case 0: return original.normalizedImage
        case 1: return actual.normalizedImage
        case 2: return result.image
        default: return result.residualImage
        }
    }
}
