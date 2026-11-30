import SwiftUI
import UIKit

struct ReconstructionView: View {
    @Environment(\.scenePhase) private var scenePhase
    let original: ImportedImage
    let actual: ImportedImage
    let analyses: [RegionEffectAnalysis]
    @State private var recipes: [UUID: [InferredEffectStep]] = [:]
    @State private var initialized = false
    @State private var imageMode = 2
    @State private var showComparison = false
    @State private var editRecipe = false
    @State private var confirmClearRecipe = false
    @StateObject private var model = ReconstructionModel()

    private var layers: [ReconstructionLayer] {
        analyses.flatMap { analysis in
            (recipes[analysis.id] ?? []).map { step in
                ReconstructionLayer(region: step.region(in: analysis.region), steps: step.effects, opacity: step.opacity)
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                WorkflowHeader(stage: .reconstruction)
                Picker("显示图片", selection: $imageMode) {
                    Text("原图").tag(0)
                    Text("实际处理图").tag(1)
                    Text("重建图").tag(2)
                    Text("残差图").tag(3)
                }
                .pickerStyle(.segmented)
                ReconstructionPreview(original: original, actual: actual, result: model.result, mode: imageMode)
                if model.running { ProgressView("正在重建，可继续打开图片对比；右上角可取消…") }
                if let error = model.error { Text(error).foregroundStyle(.red) }
                Text("重建接近不代表原始流程被唯一还原；应结合残差和各区域解释判断。")
                    .font(.caption).foregroundStyle(.secondary)
                DisclosureGroup("区域方案与处理顺序", isExpanded: $editRecipe) {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("区域和步骤按列表顺序执行，重叠部分继续处理前面的输出。")
                            .font(.caption).foregroundStyle(.secondary)
                        ReconstructionRecipeEditor(analyses: analyses, recipes: $recipes)
                        Text("自动联合方案包含已评估的顺序、参数和内部范围；手动添加、移除或重排后会自动更新重建与残差，但不会重新反推参数。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }

            }.padding()
        }
        .navigationTitle("重建验证").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if model.running {
                        Button("取消重建", systemImage: "xmark.circle") { model.cancel() }
                    }
                    Divider()
                    Button("打开图片对比", systemImage: "rectangle.split.2x1") { showComparison = true }
                    Button(editRecipe ? "收起方案编辑" : "编辑区域方案", systemImage: "slider.horizontal.3") { editRecipe.toggle() }
                    Divider()
                    Button("清空重建方案", systemImage: "trash", role: .destructive) { confirmClearRecipe = true }
                        .disabled(layers.isEmpty)
                } label: { Image(systemName: "ellipsis.circle").accessibilityLabel("重建与更多操作") }
            }
        }
        .confirmationDialog("清空全部区域的重建步骤？", isPresented: $confirmClearRecipe, titleVisibility: .visible) {
            Button("清空方案", role: .destructive) { recipes = [:] }
            Button("取消", role: .cancel) { }
        }
        .sheet(isPresented: $showComparison) {
            ComparisonView(original: original, processed: actual, reconstruction: model.result)
        }
        .onAppear {
            guard !initialized else {
                if model.result == nil && !model.running && model.error == nil { scheduleReconstruction() }
                return
            }
            for analysis in analyses {
                if analysis.conclusion == .compositeCandidate,
                   let best = analysis.jointSearch?.candidates.filter(\.supported).min(by: { $0.penalizedError < $1.penalizedError }) {
                    recipes[analysis.id] = best.steps
                } else if case let .candidate(kind) = analysis.conclusion,
                          let candidate = analysis.candidates.first(where: { $0.supported && $0.parameters.kind == kind }) {
                    recipes[analysis.id] = [InferredEffectStep(parameters: candidate.parameters)]
                }
            }
            if recipes.values.allSatisfy({ $0.isEmpty }) { editRecipe = true }
            initialized = true
            scheduleReconstruction()
        }
        .onChange(of: recipes) { _, _ in
            if initialized { scheduleReconstruction() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in model.cancel() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { model.cancel() }
            else if initialized && model.result == nil && model.error == nil { scheduleReconstruction() }
        }
        .onDisappear { if !showComparison { model.invalidate() } }
    }

    private func scheduleReconstruction() {
        model.schedule(original: original.normalizedImage, actual: actual.normalizedImage, layers: layers)
    }
}
