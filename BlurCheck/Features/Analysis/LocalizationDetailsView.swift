import SwiftUI

/// Localization evidence is subordinate to effect inference, not a workflow gate.
struct LocalizationDetailsView: View {
    let result: DifferenceResult
    let layer: Int
    let processed: CGImage
    @State private var probe: CGPoint?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("分析区域：\(result.regions.count) 个 · \(result.sourceSize.description)").font(.caption)
            Image(decorative: layer == 0 ? result.heatmap : processed, scale: 1)
                .resizable().scaledToFit()
                .overlay {
                    GeometryReader { geometry in
                        ZStack {
                        if layer == 0, let probe {
                            Image(systemName: "plus.circle.fill")
                                .foregroundStyle(.white, .black)
                                .position(x: probe.x * geometry.size.width, y: probe.y * geometry.size.height)
                        }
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
                    .contentShape(Rectangle())
                    .gesture(LongPressGesture(minimumDuration: 0.35, maximumDistance: 20)
                        .sequenced(before: DragGesture(minimumDistance: 0))
                        .onChanged { value in
                            guard layer == 0 else { return }
                            if case let .second(true, drag?) = value {
                                probe = CGPoint(x: min(1, max(0, drag.location.x / max(1, geometry.size.width))),
                                                y: min(1, max(0, drag.location.y / max(1, geometry.size.height))))
                            }
                        })
                    }
                }
            if layer == 0 {
                if let probe {
                    let map = result.combined
                    let x = min(map.width - 1, Int(probe.x * CGFloat(map.width)))
                    let y = min(map.height - 1, Int(probe.y * CGFloat(map.height)))
                    Text(String(format: "像素 (%d, %d) · 综合差异 %.6f", x, y, map.values[y * map.width + x]))
                        .font(.caption.monospacedDigit()).accessibilityLabel("热力图采样值")
                } else {
                    Text("长按热力图查看该点数值，保持按住可拖动采样。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Text("差异图仅用于定位。固定色标黑→红→黄→白，不代表模糊半径、效果类型或置信度。")
                .font(.caption).foregroundStyle(.secondary)
            ForEach(Array(result.regions.enumerated()), id: \.element.id) { index, region in
                Text("区域 \(index + 1)：(\(Int(region.pixelBounds.minX)), \(Int(region.pixelBounds.minY))) · \(Int(region.pixelBounds.width)) × \(Int(region.pixelBounds.height)) 像素")
                    .font(.caption.monospacedDigit())
            }
        }.padding(.top, 8)
        .onChange(of: layer) { _, _ in probe = nil }
    }

    private func displayBounds(_ bounds: CGRect, size: CGSize) -> CGRect {
        CGRect(x: bounds.minX / CGFloat(result.sourceSize.width) * size.width,
            y: bounds.minY / CGFloat(result.sourceSize.height) * size.height,
            width: bounds.width / CGFloat(result.sourceSize.width) * size.width,
            height: bounds.height / CGFloat(result.sourceSize.height) * size.height)
    }
}
