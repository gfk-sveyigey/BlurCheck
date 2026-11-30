import SwiftUI
import UIKit

struct DifferenceAnalysisView: View {
    @Environment(\.scenePhase) private var scenePhase
    let original: ImportedImage
    let processed: ImportedImage
    @StateObject private var model = DifferenceAnalysisModel()
    @State private var selections: [ManualSelection] = []
    @State private var layer = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("差异定位与效果推断分开执行。当前支持 Gaussian Blur、Solid Mask、Alpha Mask 和 Pixelation 候选，不能确定时返回 Unknown。")
                    .font(.callout).foregroundStyle(.secondary)
                RegionEditorView(image: original.normalizedImage, selections: $selections)
                    .disabled(model.isRunning)
                Button {
                    Task { await model.analyze(original: original, processed: processed, selections: selections) }
                } label: { Label(selections.isEmpty ? "分析全图差异" : "分析选区差异", systemImage: "viewfinder") }
                    .buttonStyle(.borderedProminent).disabled(model.isRunning)
                Button {
                    Task { await model.analyzeEffects(original: original, processed: processed, selections: selections) }
                } label: { Label("分析各区域效果候选", systemImage: "wand.and.stars") }
                    .buttonStyle(.bordered)
                    .disabled(model.isRunning || (selections.isEmpty && (model.result?.regions.isEmpty ?? true)))
                if model.isRunning {
                    ProgressView("正在分析，请稍候；大图参数搜索可能耗时较长…")
                    Button("取消分析", role: .cancel) { model.cancel() }
                }
                if !model.effectResults.isEmpty {
                    EffectResultsView(results: model.effectResults)
                    NavigationLink {
                        ReconstructionView(original: original, actual: processed, analyses: model.effectResults)
                    } label: { Label("重建、组合与残差对比", systemImage: "square.stack.3d.up") }
                        .buttonStyle(.borderedProminent).disabled(model.isRunning)
                }
                if let error = model.error { Text(error).foregroundStyle(.red) }
                if let result = model.result {
                    Text("分析栅格 \(result.combined.width) × \(result.combined.height)；原图 \(result.sourceSize.description)")
                        .font(.caption)
                    Picker("差异显示", selection: $layer) {
                        Text("热力图").tag(0)
                        Text("区域").tag(1)
                    }.pickerStyle(.segmented)
                    Image(decorative: layer == 0 ? result.heatmap : processed.normalizedImage, scale: 1)
                        .resizable().scaledToFit()
                        .overlay {
                            GeometryReader { geometry in
                                ForEach(Array(result.regions.enumerated()), id: \.element.id) { index, region in
                                    let rect = displayBounds(region.pixelBounds, size: geometry.size, source: result.sourceSize)
                                    Rectangle().stroke(.cyan, lineWidth: 2)
                                        .overlay(alignment: .topLeading) {
                                            Text("\(index + 1)").font(.caption2).padding(2).background(.black).foregroundStyle(.white)
                                        }
                                        .frame(width: rect.width, height: rect.height)
                                        .position(x: rect.midX, y: rect.midY)
                                }
                            }
                        }
                    Text("热力图固定色标：黑色 0 → 红色 → 黄色 → 白色 1。区域分数为未经校准的差异强度，并非效果概率。")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("检测到 \(result.regions.count) 个变化区域").font(.headline)
                    if !result.regions.isEmpty {
                        Button("将全部检测区域转为可调选区") {
                            selections = result.regions.map { region in
                                let rect = region.pixelBounds
                                let width = CGFloat(result.sourceSize.width), height = CGFloat(result.sourceSize.height)
                                return ManualSelection.rectangle(
                                    from: CGPoint(x: rect.minX / width, y: rect.minY / height),
                                    to: CGPoint(x: rect.maxX / width, y: rect.maxY / height))
                            }
                        }.buttonStyle(.bordered)
                        Text("转换后在上方选择「调整」，编辑任意选区，再重新分析。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(Array(result.regions.enumerated()), id: \.element.id) { index, region in
                        VStack(alignment: .leading, spacing: 4) {
                            Text("区域 \(index + 1)").font(.subheadline.bold())
                            Text("左上 (\(Int(region.pixelBounds.minX)), \(Int(region.pixelBounds.minY))) · \(Int(region.pixelBounds.width)) × \(Int(region.pixelBounds.height)) px")
                            Text("平均差异强度 \(region.meanDifference, format: .number.precision(.fractionLength(3)))")
                        }.font(.caption)
                    }
                }
            }.padding()
        }
        .navigationTitle("差异分析").navigationBarTitleDisplayMode(.inline)
        .onChange(of: selections) { _, _ in model.invalidate() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in model.cancel() }
        .onChange(of: scenePhase) { _, phase in if phase != .active { model.cancel() } }
        .onDisappear { model.cancel() }
    }

    private func displayBounds(_ bounds: CGRect, size: CGSize, source: PixelSize) -> CGRect {
        CGRect(x: bounds.minX / CGFloat(source.width) * size.width,
               y: bounds.minY / CGFloat(source.height) * size.height,
               width: bounds.width / CGFloat(source.width) * size.width,
               height: bounds.height / CGFloat(source.height) * size.height)
    }
}
