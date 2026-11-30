import SwiftUI
import UIKit

struct DifferenceAnalysisView: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var analysisPreferences: AnalysisPreferences
    let original: ImportedImage
    let processed: ImportedImage
    @StateObject private var model = DifferenceAnalysisModel()
    @State private var isSelectingRegions = false
    @State private var showSelectionSettings = false
    @State private var showEffectSettings = false
    @State private var newRegionMode: RegionPartitionMode = .whole
    @State private var selectedID: UUID?
    @State private var selections: [ManualSelection] = []
    @State private var showReconstruction = false
    @State private var confirmClearSelections = false
    @State private var showComparison = false
    @State private var showLocalization = false
    @State private var showResults = false
    @State private var useOriginalCanvas = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                WorkflowHeader(stage: .analysis)
                Text(isSelectingRegions ? "正在选取选区：拖动新建、移动或调整矩形；再次点击右上角选区图标退出。" : "点击右上角选区图标圈定范围，或从更多菜单开始自动分析；不需要预先知道效果类型。")
                    .font(.callout).foregroundStyle(.secondary)
                Text(useOriginalCanvas ? "原图 · 分析范围" : "实际处理图 · 分析范围").font(.headline)
                RegionEditorView(image: useOriginalCanvas ? original.normalizedImage : processed.normalizedImage, selections: $selections, newRegionMode: $newRegionMode, selectedID: $selectedID, isEditing: isSelectingRegions && !model.isRunning)
                Text(selections.isEmpty ? "未手动圈选：自动定位后推断效果。" : "已选择 \(selections.count) 个逻辑范围：按各自的整体/分割设置分析。")
                    .font(.caption).foregroundStyle(.secondary)
                Text(analysisPreferences.ignoreSmallDifferences ? "当前忽略微小差异，可在右上角关闭过滤。" : "当前保留微小差异，也可能包含压缩和噪声；证据不足时仍无法确定效果。")
                    .font(.caption).foregroundStyle(.secondary)
                Text("已启用效果：" + EffectKind.allCases.filter { analysisPreferences.enabledEffects.contains($0) }.map(\.title).joined(separator: "、"))
                    .font(.caption).foregroundStyle(.secondary)
                if model.isRunning { ProgressView("正在分析，可在右上角取消…") }
                if let error = model.error { Text(error).foregroundStyle(.red) }

            }.padding()
        }
        .navigationTitle("效果分析").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    isSelectingRegions.toggle()
                } label: {
                    Image(systemName: isSelectingRegions ? "checkmark.rectangle" : "rectangle.dashed")
                        .foregroundStyle(isSelectingRegions ? Color.accentColor : Color.primary)
                }
                .accessibilityLabel(isSelectingRegions ? "完成选取选区" : "选取选区")
                .accessibilityValue(isSelectingRegions ? "已开启" : "已关闭")
                .disabled(model.isRunning)
                Menu {
                    if model.isRunning {
                        Button("取消分析", systemImage: "xmark.circle") { model.cancel() }
                    } else {
                        Button("查看分析结果", systemImage: "list.bullet.rectangle") { showResults = true }
                            .disabled(model.effectResults.isEmpty)

                        Button("分析效果候选", systemImage: "wand.and.stars") { analyzeEffects() }
                            .disabled(analysisPreferences.enabledEffects.isEmpty)
                        Button("选区变化", systemImage: "viewfinder") { showLocalization = true }
                        Button("重建、组合与残差", systemImage: "square.stack.3d.up") { showReconstruction = true }
                    }
                    Section("分析设置") {
                        Button("选区设置", systemImage: "rectangle.dashed") { showSelectionSettings = true }
                            .disabled(model.isRunning)
                        Button("效果分析设置", systemImage: "slider.horizontal.3") { showEffectSettings = true }
                            .disabled(model.isRunning)
                        Toggle("忽略微小差异", isOn: $analysisPreferences.ignoreSmallDifferences)
                            .disabled(model.isRunning)
                    }
                    Divider()
                    Button("打开图片对比", systemImage: "rectangle.split.2x1") { showComparison = true }
                    Picker("选区底图", selection: $useOriginalCanvas) {
                        Text("实际处理图").tag(false)
                        Text("原图").tag(true)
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
            Button("清除选区", role: .destructive) { selections = []; selectedID = nil }
            Button("取消", role: .cancel) { }
        }
        .navigationDestination(isPresented: $showReconstruction) {
            ReconstructionView(original: original, actual: processed, analyses: reconstructionAnalyses)
        }
        .navigationDestination(isPresented: $showLocalization) {
            RegionChangesView(original: original, processed: processed, selections: selections,
                policy: analysisPreferences.smallDifferencePolicy, model: model) {
                    convertRegions(); showLocalization = false
                }
        }
        .sheet(isPresented: $showResults) {
            NavigationStack {
                ScrollView {
                    EffectResultsView(results: model.effectResults).padding()
                }
                .navigationTitle("分析结果")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { showResults = false } } }
            }
        }
        .sheet(isPresented: $showComparison) {
            ComparisonView(original: original, processed: processed)
        }
        .sheet(isPresented: $showSelectionSettings) {
            SelectionSettingsView(selections: $selections, newRegionMode: $newRegionMode, selectedID: $selectedID)
        }
        .sheet(isPresented: $showEffectSettings) { EffectAnalysisSettingsView() }
        .onChange(of: analysisPreferences.enableJointInference) { _, _ in model.invalidate() }
        .onChange(of: analysisPreferences.enabledEffects) { _, _ in model.invalidate() }
        .onChange(of: model.effectResults.count) { _, count in
            if count > 0 { showResults = true }
        }
        .onChange(of: analysisPreferences.ignoreSmallDifferences) { _, _ in model.invalidate() }
        .onChange(of: selections) { _, _ in model.invalidate() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in model.cancel() }
        .onChange(of: scenePhase) { _, phase in if phase != .active { model.cancel() } }
        .onDisappear { if !showComparison && !showLocalization { model.cancel() } }
    }

    private var reconstructionAnalyses: [RegionEffectAnalysis] {
        if !model.effectResults.isEmpty { return model.effectResults }
        let size = original.pixelSize
        let regions: [EffectRegion] = selections.isEmpty
            ? [EffectRegion(bounds: CGRect(x: 0, y: 0, width: size.width, height: size.height))]
            : selections.map { EffectRegion(id: $0.id, bounds: $0.pixelBounds(in: size), selection: $0) }
        return regions.map { region in
            var analysis = RegionEffectAnalysis(region: region, conclusion: .unknown,
                candidates: [], reason: "手动重建区域，尚未进行效果分析。", evaluatedPixels: 0)
            analysis.isManualReconstructionRegion = true
            return analysis
        }
    }

    private func analyzeEffects() {
        let policy = analysisPreferences.smallDifferencePolicy
        let enabledEffects = analysisPreferences.enabledEffects
        let joint = analysisPreferences.enableJointInference
        Task {
            // Whole manual regions do not require an automatic localization step.
            if selections.isEmpty && (model.result == nil || model.result?.smallDifferencePolicy != policy) {
                await model.analyze(original: original, processed: processed, selections: [], smallDifferencePolicy: policy)
                guard model.result != nil else { return }
            }
            guard !Task.isCancelled else { return }
            await model.analyzeEffects(original: original, processed: processed, selections: selections, smallDifferencePolicy: policy, enabledEffects: enabledEffects, enableJointInference: joint)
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
