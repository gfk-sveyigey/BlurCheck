import SwiftUI

struct DifferenceAnalysisView: View {
    let original: ImportedImage
    let processed: ImportedImage
    @StateObject private var model = DifferenceAnalysisModel()
    @State private var selections: [ManualSelection] = []
    @State private var layer = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("差异定位不代表效果识别。此阶段不判断模糊、遮罩等效果类型。")
                    .font(.callout).foregroundStyle(.secondary)
                RegionEditorView(image: original.normalizedImage, selections: $selections)
                    .disabled(model.isRunning)
                Button {
                    Task { await model.analyze(original: original, processed: processed, selections: selections) }
                } label: { Label(selections.isEmpty ? "分析全图差异" : "分析选区差异", systemImage: "viewfinder") }
                    .buttonStyle(.borderedProminent).disabled(model.isRunning)
                if model.isRunning { ProgressView("正在提取多尺度特征和区域…") }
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
        .onDisappear { model.invalidate() }
    }

    private func displayBounds(_ bounds: CGRect, size: CGSize, source: PixelSize) -> CGRect {
        CGRect(x: bounds.minX / CGFloat(source.width) * size.width,
               y: bounds.minY / CGFloat(source.height) * size.height,
               width: bounds.width / CGFloat(source.width) * size.width,
               height: bounds.height / CGFloat(source.height) * size.height)
    }
}
