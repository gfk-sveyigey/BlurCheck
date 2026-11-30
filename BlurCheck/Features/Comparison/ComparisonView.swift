import SwiftUI

struct ComparisonView: View {
    let original: ImportedImage
    let processed: ImportedImage
    @State private var mode = 0
    @State private var fraction = 0.5

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Picker("对比模式", selection: $mode) {
                    Text("双图").tag(0)
                    Text("滑动").tag(1)
                }.pickerStyle(.segmented)
                NavigationLink {
                    DifferenceAnalysisView(original: original, processed: processed)
                } label: { Label("差异分析与选区", systemImage: "viewfinder") }
                    .buttonStyle(.borderedProminent)
                Text(original.pixelSize.description).font(.caption.monospacedDigit())
                if mode == 0 {
                    labeledImage(original, label: "Before · Original")
                    labeledImage(processed, label: "After · Processed")
                } else {
                    Text("左侧 Original / 右侧 Processed").font(.caption)
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            preview(processed)
                            preview(original).mask(alignment: .leading) {
                                Rectangle().frame(width: geometry.size.width * fraction)
                            }
                            Rectangle().fill(.white).frame(width: 2)
                                .offset(x: geometry.size.width * fraction)
                        }
                    }
                    .aspectRatio(CGFloat(original.pixelSize.width) / CGFloat(original.pixelSize.height), contentMode: .fit)
                    Slider(value: $fraction, in: 0...1).accessibilityLabel("Before / After 分界位置")
                }
            }.padding()
        }.navigationTitle("图片对比").navigationBarTitleDisplayMode(.inline)
    }

    private func preview(_ image: ImportedImage) -> some View {
        Image(decorative: image.normalizedImage, scale: 1).resizable().scaledToFit()
    }

    private func labeledImage(_ image: ImportedImage, label: String) -> some View {
        VStack(alignment: .leading) {
            Text(label).font(.headline)
            preview(image).accessibilityLabel(label)
        }
    }
}
