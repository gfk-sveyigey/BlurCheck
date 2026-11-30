import SwiftUI

/// Localization evidence is subordinate to effect inference, not a workflow gate.
struct LocalizationDetailsView: View {
    let result: DifferenceResult
    let layer: Int
    let processed: CGImage

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("分析区域：\(result.regions.count) 个 · \(result.sourceSize.description)").font(.caption)
            Image(decorative: layer == 0 ? result.heatmap : processed, scale: 1)
                .resizable().scaledToFit()
                .overlay {
                    GeometryReader { geometry in
                        ForEach(Array(result.regions.enumerated()), id: \.element.id) { index, region in
                            let rect = displayBounds(region.pixelBounds, size: geometry.size)
                            Rectangle().stroke(.cyan, lineWidth: 2)
                                .overlay(alignment: .topLeading) {
                                    Text("\(index + 1)").font(.caption2).padding(2).background(.black).foregroundStyle(.white)
                                }
                                .frame(width: rect.width, height: rect.height)
                                .position(x: rect.midX, y: rect.midY)
                        }
                    }
                }
            Text("差异图仅用于定位。固定色标黑→红→黄→白，不代表模糊半径、效果类型或置信度。")
                .font(.caption).foregroundStyle(.secondary)
            ForEach(Array(result.regions.enumerated()), id: \.element.id) { index, region in
                Text("区域 \(index + 1)：(\(Int(region.pixelBounds.minX)), \(Int(region.pixelBounds.minY))) · \(Int(region.pixelBounds.width)) × \(Int(region.pixelBounds.height)) 像素")
                    .font(.caption.monospacedDigit())
            }
        }.padding(.top, 8)
    }

    private func displayBounds(_ bounds: CGRect, size: CGSize) -> CGRect {
        CGRect(x: bounds.minX / CGFloat(result.sourceSize.width) * size.width,
            y: bounds.minY / CGFloat(result.sourceSize.height) * size.height,
            width: bounds.width / CGFloat(result.sourceSize.width) * size.width,
            height: bounds.height / CGFloat(result.sourceSize.height) * size.height)
    }
}
