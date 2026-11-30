import SwiftUI

/// Optional localization tool, separate from reverse-effect inference.
struct RegionChangesView: View {
    let original: ImportedImage
    let processed: ImportedImage
    let selections: [ManualSelection]
    let policy: SmallDifferencePolicy
    @ObservedObject var model: DifferenceAnalysisModel
    let useRegions: () -> Void
    @State private var layer = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(selections.isEmpty ? "定位整张图片的变化。" : "定位当前手动选区内的变化。")
                    .foregroundStyle(.secondary)
                Text("这里只定位变化，不识别效果类型或反推参数。")
                    .font(.caption).foregroundStyle(.secondary)
                if model.isRunning { ProgressView("正在定位变化…") }
                if let error = model.error { Text(error).foregroundStyle(.red) }
                if let result = model.result {
                    Picker("显示方式", selection: $layer) {
                        Text("差异热力图").tag(0)
                        Text("处理图与区域").tag(1)
                    }.pickerStyle(.segmented)
                    LocalizationDetailsView(result: result, layer: layer, processed: processed.normalizedImage)
                } else if !model.isRunning {
                    ContentUnavailableView("尚未定位变化", systemImage: "viewfinder",
                        description: Text("从右上角开始定位。"))
                }
            }.padding()
        }
        .navigationTitle("选区变化").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if model.isRunning {
                        Button("取消定位", systemImage: "xmark.circle") { model.cancel() }
                    } else {
                        Button("重新定位变化", systemImage: "viewfinder") { locate() }
                        Button("将变化区域转为可调选区", systemImage: "rectangle.dashed", action: useRegions)
                            .disabled(model.result?.regions.isEmpty ?? true)
                    }
                } label: { Image(systemName: "ellipsis.circle").accessibilityLabel("变化定位操作") }
            }
        }
        .task {
            if model.result == nil && !model.isRunning {
                await model.analyze(original: original, processed: processed, selections: selections, smallDifferencePolicy: policy)
            }
        }
        .onDisappear { model.cancel() }
    }
    private func locate() {
        Task { await model.analyze(original: original, processed: processed, selections: selections, smallDifferencePolicy: policy) }
    }
}
