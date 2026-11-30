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
                    Text("所有图片仅在本机处理。第一阶段提供图片导入与对比，尚未提供效果识别。")
                        .foregroundStyle(.secondary)
                    ImageImportCard(title: "Original · 原始图片", image: model.original, selection: $originalSelection)
                    ImageImportCard(title: "Processed · 处理图片", image: model.processed, selection: $processedSelection)
                    Button("交换两张图片", systemImage: "arrow.up.arrow.down") { model.swap() }
                        .disabled(model.original == nil || model.processed == nil || model.loading)
                    Label(model.validation.message, systemImage: model.validation == .valid ? "checkmark.circle" : "info.circle")
                        .foregroundStyle(model.validation == .valid ? Color.green : Color.secondary)
                    if model.loading { ProgressView("正在解码和归一化图片…") }
                    if let error = model.errorMessage { Text(error).foregroundStyle(.red).accessibilityAddTraits(.isStaticText) }
                    if model.validation == .valid, let original = model.original, let processed = model.processed {
                        NavigationLink {
                            ComparisonView(original: original, processed: processed)
                        } label: { Label("查看 Before / After", systemImage: "rectangle.split.2x1") }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .padding()
            }
            .navigationTitle("BlurCheck")
            .disabled(model.loading)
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
