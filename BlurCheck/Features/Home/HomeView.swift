import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct HomeView: View {
    @StateObject private var model = ImageImportModel()
    @State private var activeSlot: ImageImportModel.Slot = .original
    @State private var photoSelection: PhotosPickerItem?
    @State private var sourceDialog = false
    @State private var showPhotos = false
    @State private var showFiles = false
    @State private var showComparison = false
    @State private var showEffectSettings = false
    @State private var showAnalysis = false
    @State private var confirmClear = false
    @State private var incomingFile: URL?
    @State private var showFileTarget = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    WorkflowHeader(stage: .importing)
                    Text("导入原图与处理图").font(.title2.bold())
                    Text("点击图片区域，从照片图库或文件导入。所有分析均在本机完成。")
                        .foregroundStyle(.secondary)
                    HStack(alignment: .top, spacing: 12) {
                        ImageImportCard(title: "原图", image: model.original) { choose(.original) }
                        ImageImportCard(title: "对比图", image: model.processed) { choose(.processed) }
                    }.disabled(model.loading)
                    Label(model.validation.message, systemImage: model.validation == .valid ? "checkmark.circle" : "info.circle")
                        .foregroundStyle(model.validation == .valid ? Color.green : Color.secondary)
                    if model.validation == .valid {
                        Text("图片已就绪，可开始效果分析；图片对比可随时打开。").font(.caption).foregroundStyle(.secondary)
                    }
                    Button { showAnalysis = true } label: {
                        Label("开始分析", systemImage: "wand.and.stars")
                            .frame(maxWidth: .infinity).padding(.vertical, 8)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.validation != .valid || model.loading)
                    if model.loading { ProgressView("正在读取和解码图片，可在右上角取消…") }
                    if let error = model.errorMessage { Text(error).foregroundStyle(.red) }
                }.padding()
            }
            .navigationTitle("BlurCheck")
            .toolbarTitleDisplayMode(.inlineLarge)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("效果分析设置", systemImage: "slider.horizontal.3") { showEffectSettings = true }
                        Button("图片对比", systemImage: "rectangle.split.2x1") { showComparison = true }
                            .disabled(model.validation != .valid || model.loading)
                        Button("交换两张图片", systemImage: "arrow.up.arrow.down") { model.swap() }
                            .disabled(model.original == nil || model.processed == nil || model.loading)
                        if model.loading {
                            Button("取消导入", systemImage: "xmark.circle") { model.cancel() }
                        }
                        Divider()
                        Button("清除图片与结果", systemImage: "trash", role: .destructive) { confirmClear = true }
                            .disabled(model.original == nil && model.processed == nil && !model.loading)
                    } label: { Image(systemName: "ellipsis.circle").accessibilityLabel("更多操作") }
                }
            }
            .confirmationDialog("选择图片来源", isPresented: $sourceDialog, titleVisibility: .visible) {
                Button("照片图库") { showPhotos = true }
                Button("文件") { showFiles = true }
                Button("取消", role: .cancel) { }
            }
            .confirmationDialog("清除已导入图片和分析结果？", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("清除", role: .destructive) { model.clear(); photoSelection = nil }
                Button("取消", role: .cancel) { }
            }
            .confirmationDialog("将传入文件导入到", isPresented: $showFileTarget, titleVisibility: .visible) {
                Button("原始图片") { importIncoming(into: .original) }
                Button("处理后的图片") { importIncoming(into: .processed) }
                Button("取消", role: .cancel) { incomingFile = nil }
            }
            .onOpenURL { url in
                guard url.isFileURL else { return }
                guard !model.loading else {
                    model.errorMessage = "正在导入图片，请等待完成后重新打开文件。"
                    return
                }
                incomingFile = url; showFileTarget = true
            }
            .photosPicker(isPresented: $showPhotos, selection: $photoSelection, matching: .images, preferredItemEncoding: .current)
            .fileImporter(isPresented: $showFiles, allowedContentTypes: [.image], allowsMultipleSelection: false) { result in
                switch result {
                case let .success(urls):
                    guard let url = urls.first else { return }
                    let slot = activeSlot
                    Task { await model.loadFile(url, into: slot) }
                case let .failure(error):
                    let failure = error as NSError
                    if failure.domain != NSCocoaErrorDomain || failure.code != NSUserCancelledError {
                        model.errorMessage = error.localizedDescription
                    }
                }
            }
            .onChange(of: photoSelection) { _, item in
                guard let item else { return }
                let slot = activeSlot
                Task { await model.load(item, into: slot); photoSelection = nil }
            }
            .sheet(isPresented: $showComparison) {
                if let original = model.original, let processed = model.processed {
                    ComparisonView(original: original, processed: processed)
                }
            }
            .sheet(isPresented: $showEffectSettings) { EffectAnalysisSettingsView() }
            .navigationDestination(isPresented: $showAnalysis) {
                if let original = model.original, let processed = model.processed {
                    DifferenceAnalysisView(original: original, processed: processed)
                }
            }
        }
    }

    private func importIncoming(into slot: ImageImportModel.Slot) {
        guard let url = incomingFile else { return }
        incomingFile = nil
        Task { await model.loadFile(url, into: slot) }
    }

    private func choose(_ slot: ImageImportModel.Slot) {
        guard !model.loading else { return }
        activeSlot = slot; sourceDialog = true
    }
}
