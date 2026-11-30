import SwiftUI
import PhotosUI

struct HomeView: View {
    @StateObject private var model = ImageImportModel()
    @State private var originalSelection: PhotosPickerItem?
    @State private var processedSelection: PhotosPickerItem?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("图像效果逆向分析").font(.title2.bold())
                    Text("所有图片仅在本机处理。支持差异定位、多区域选区和本地效果候选分析。")
                        .foregroundStyle(.secondary)
                    ImageImportCard(title: "Original · 原始图片", image: model.original, selection: $originalSelection).disabled(model.loading)
                    ImageImportCard(title: "Processed · 处理图片", image: model.processed, selection: $processedSelection).disabled(model.loading)
                    Button("交换两张图片", systemImage: "arrow.up.arrow.down") { model.swap() }
                        .disabled(model.original == nil || model.processed == nil || model.loading)
                    Label(model.validation.message, systemImage: model.validation == .valid ? "checkmark.circle" : "info.circle")
                        .foregroundStyle(model.validation == .valid ? Color.green : Color.secondary)
                    if model.loading {
                        ProgressView("正在解码和归一化图片…")
                        Button("取消导入", role: .cancel) { model.cancel() }
                    }
                    Button("清除已导入图片与结果", role: .destructive) {
                        model.clear(); originalSelection = nil; processedSelection = nil
                    }.disabled(model.original == nil && model.processed == nil && !model.loading)
                    if let error = model.errorMessage { Text(error).foregroundStyle(.red).accessibilityAddTraits(.isStaticText) }
                    if model.validation == .valid, let original = model.original, let processed = model.processed {
                        NavigationLink {
                            ComparisonView(original: original, processed: processed)
                        } label: { Label("查看 Before / After", systemImage: "rectangle.split.2x1") }
                        .buttonStyle(.borderedProminent).disabled(model.loading)
                    }
                }
                .padding()
            }
            .navigationTitle("BlurCheck")
            .onChange(of: originalSelection) { _, item in
                guard let item else { return }
                Task { await model.load(item, into: .original); originalSelection = nil }
            }
            .onChange(of: processedSelection) { _, item in
                guard let item else { return }
                Task { await model.load(item, into: .processed); processedSelection = nil }
            }
        }
    }
}
