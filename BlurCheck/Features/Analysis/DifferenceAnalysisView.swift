import SwiftUI
import UIKit

struct DifferenceAnalysisView: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var analysisPreferences: AnalysisPreferences
    let original: ImportedImage
    let processed: ImportedImage
    @StateObject private var model = DifferenceAnalysisModel()
    @State private var selections: [ManualSelection] = []
    @State private var layer = 0
    @State private var showReconstruction = false
    @State private var confirmClearSelections = false
    @State private var showComparison = false
    @State private var showLocalization = false
    @State private var useOriginalCanvas = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                WorkflowHeader(stage: .analysis)
                Text("圈定疑似处理范围，或直接从右上角开始自动分析；不需要预先知道效果类型。")
                    .font(.callout).foregroundStyle(.secondary)
                Text(useOriginalCanvas ? "原图 · 分析范围" : "实际处理图 · 分析范围").font(.headline)
                RegionEditorView(image: useOriginalCanvas ? original.normalizedImage : processed.normalizedImage, selections: $selections)
                    .disabled(model.isRunning)
                Text(selections.isEmpty ? "未手动圈选：自动定位后推断效果。" : "已选择 \(selections.count) 个逻辑范围：按各自的整体/分割设置分析。")
                    .font(.caption).foregroundStyle(.secondary)
                Text(analysisPreferences.ignoreSmallDifferences ? "当前忽略微小差异，可在右上角关闭过滤。" : "当前保留微小差异，也可能包含压缩和噪声；证据不足时仍无法确定效果。")
                    .font(.caption).foregroundStyle(.secondary)
                if model.isRunning { ProgressView("正在分析，可在右上角取消…") }
                if !model.effectResults.isEmpty { EffectResultsView(results: model.effectResults) }
                if let error = model.error { Text(error).foregroundStyle(.red) }
                if let result = model.result {
                    DisclosureGroup("定位辅助与差异图", isExpanded: $showLocalization) {
                        LocalizationDetailsView(result: result, layer: layer, processed: processed.normalizedImage)
                    }
                }
            }.padding()
        }
        .navigationTitle("效果分析").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if model.isRunning {
                        Button("取消分析", systemImage: "xmark.circle") { model.cancel() }
                    } else {
                        Button("分析效果候选", systemImage: "wand.and.stars") { analyzeEffects() }
                        Button(selections.isEmpty ? "定位全图变化" : "定位选区变化", systemImage: "viewfinder") {
                            Task { await model.analyze(original: original, processed: processed, selections: selections, smallDifferencePolicy: analysisPreferences.smallDifferencePolicy) }
                        }
                        Button("重建、组合与残差", systemImage: "square.stack.3d.up") { showReconstruction = true }
                            .disabled(model.effectResults.isEmpty)
                    }
                    Section("分析设置") {
                        Toggle("忽略微小差异", isOn: $analysisPreferences.ignoreSmallDifferences)
                            .disabled(model.isRunning)
                    }
                    Divider()
                    Button("打开图片对比", systemImage: "rectangle.split.2x1") { showComparison = true }
                    Picker("选区底图", selection: $useOriginalCanvas) {
                        Text("实际处理图").tag(false)
                        Text("原图").tag(true)
                    }
                    if model.result != nil {
                        Divider()
                        Picker("差异显示", selection: $layer) {
                            Text("差异热力图").tag(0)
                            Text("处理图与区域").tag(1)
                        }
                        Button("将分析区域转为可调选区", systemImage: "rectangle.dashed") { convertRegions() }
                            .disabled(model.isRunning || (model.result?.regions.isEmpty ?? true))
                    }
                    if !selections.isEmpty {
                        Divider()
                        Button("清除全部选区", systemImage: "trash", role: .destructive) { confirmClearSelections = true }
                            .disabled(model.isRunning)
                    }
                } label: { Image(systemName: "ellipsis.circle").accessibilityLabel("分析与更多操作") }
            }
        }
        .confirmationDialog("清除全部选区？", isPresented: $confirmClearSelections, titleVisibility: .visible) {
            Button("清除选区", role: .destructive) { selections = [] }
            Button("取消", role: .cancel) { }
        }
        .navigationDestination(isPresented: $showReconstruction) {
            ReconstructionView(original: original, actual: processed, analyses: model.effectResults)
        }
        .sheet(isPresented: $showComparison) {
            ComparisonView(original: original, processed: processed)
        }
        .onChange(of: layer) { _, _ in showLocalization = true }
        .onChange(of: analysisPreferences.ignoreSmallDifferences) { _, _ in model.invalidate() }
        .onChange(of: selections) { _, _ in model.invalidate() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in model.cancel() }
        .onChange(of: scenePhase) { _, phase in if phase != .active { model.cancel() } }
        .onDisappear { if !showComparison { model.cancel() } }
    }

    private func analyzeEffects() {
        let policy = analysisPreferences.smallDifferencePolicy
        Task {
            // Whole manual regions do not require an automatic localization step.
            if selections.isEmpty && (model.result == nil || model.result?.smallDifferencePolicy != policy) {
                await model.analyze(original: original, processed: processed, selections: [], smallDifferencePolicy: policy)
                guard model.result != nil else { return }
            }
            guard !Task.isCancelled else { return }
            await model.analyzeEffects(original: original, processed: processed, selections: selections, smallDifferencePolicy: policy)
        }
    }

    private func convertRegions() {
        guard let result = model.result else { return }
        selections = result.regions.map { region in
            if let selection = region.selection, selection.partitionMode == .whole { return selection }
            let rect = region.pixelBounds
            let width = CGFloat(result.sourceSize.width), height = CGFloat(result.sourceSize.height)
            return ManualSelection.rectangle(from: CGPoint(x: rect.minX / width, y: rect.minY / height),
                to: CGPoint(x: rect.maxX / width, y: rect.maxY / height))
        }
    }

}
