import SwiftUI

/// Auxiliary modal only. It never creates or resets an analysis/reconstruction.
struct ComparisonView: View {
    let original: ImportedImage
    let processed: ImportedImage
    var reconstruction: ReconstructionResult? = nil
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var preferences: ComparisonPreferences

    private var availableSources: [ComparisonSource] {
        reconstruction == nil ? [.original, .processed] : ComparisonSource.allCases
    }
    private var leftSource: ComparisonSource { availableSources.contains(preferences.left) ? preferences.left : .original }
    private var rightSource: ComparisonSource { availableSources.contains(preferences.right) ? preferences.right : .processed }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Text(original.pixelSize.description).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    if preferences.mode == 0 {
                        labeledImage(leftSource)
                        labeledImage(rightSource)
                    } else {
                        HStack {
                            Text(leftSource.title)
                            Spacer()
                            Text(rightSource.title)
                        }.font(.caption).foregroundStyle(.secondary)
                        SwipeComparisonImage(left: image(leftSource), right: image(rightSource),
                            leftTitle: leftSource.title, rightTitle: rightSource.title, fraction: $preferences.fraction)
                        Text("直接在图片上左右拖动分界线").font(.caption).foregroundStyle(.secondary)
                    }
                    if leftSource == .residual || rightSource == .residual {
                        Text("残差为固定色标差异图；不是处理效果识别结果。").font(.caption).foregroundStyle(.secondary)
                    }
                }.padding()
            }
            .navigationTitle("图片对比").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("完成", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("对比方式", selection: $preferences.mode) {
                            Label("双图对比", systemImage: "rectangle.split.2x1").tag(0)
                            Label("图片内滑动", systemImage: "slider.horizontal.below.rectangle").tag(1)
                        }
                        Section("对比图片") {
                            Picker("左侧 / 第一张", selection: $preferences.left) {
                                ForEach(availableSources) { Text($0.title).tag($0) }
                            }
                            Picker("右侧 / 第二张", selection: $preferences.right) {
                                ForEach(availableSources) { Text($0.title).tag($0) }
                            }
                            Button("交换两侧", systemImage: "arrow.left.arrow.right") {
                                let left = leftSource, right = rightSource
                                preferences.left = right; preferences.right = left
                            }
                        }
                        if preferences.mode == 1 {
                            Button("分界线居中", systemImage: "align.horizontal.center") { preferences.fraction = 0.5 }
                        }
                    } label: { Image(systemName: "ellipsis.circle").accessibilityLabel("对比设置") }
                }
            }
            .onAppear { normalizeSources() }
            .onChange(of: availableSources) { _, _ in normalizeSources() }
        }
    }

    private func normalizeSources() {
        preferences.left = leftSource; preferences.right = rightSource
    }

    private func image(_ source: ComparisonSource) -> CGImage {
        switch source {
        case .original: return original.normalizedImage
        case .processed: return processed.normalizedImage
        case .reconstructed: return reconstruction?.image ?? original.normalizedImage
        case .residual: return reconstruction?.residualImage ?? processed.normalizedImage
        }
    }

    private func labeledImage(_ source: ComparisonSource) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(source.title).font(.headline)
            Image(decorative: image(source), scale: 1).resizable().scaledToFit().accessibilityLabel(source.title)
        }
    }
}
