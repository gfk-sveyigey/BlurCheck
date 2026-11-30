import SwiftUI

struct ResidualInspectionImage: View {
    let original: CGImage
    let actual: CGImage
    let result: ReconstructionResult
    let visualization: ResidualVisualization
    @State private var point: ResidualProbePoint?
    @State private var sample: ResidualProbeSample?
    @State private var error: String?

    var body: some View {
        Image(decorative: visualization.image, scale: 1)
            .resizable().scaledToFit()
            .accessibilityLabel("残差图，长按并拖动查看像素及局部重建误差")
            .overlay {
                GeometryReader { geometry in
                    ZStack(alignment: .topLeading) {
                        // Observe the image surface alongside the parent scroll;
                        // the floating panel keeps its own buttons/scroll gestures.
                        Color.clear
                            .contentShape(Rectangle())
                            .simultaneousGesture(LongPressGesture(minimumDuration: 0.35, maximumDistance: 10)
                                .sequenced(before: DragGesture(minimumDistance: 0))
                                .onChanged { value in
                                    if case let .second(true, drag?) = value {
                                        let nx = min(1, max(0, drag.location.x / max(1, geometry.size.width)))
                                        let ny = min(1, max(0, drag.location.y / max(1, geometry.size.height)))
                                        point = ResidualProbePoint(x: min(result.residual.width - 1, Int(nx * CGFloat(result.residual.width))),
                                                                   y: min(result.residual.height - 1, Int(ny * CGFloat(result.residual.height))))
                                    }
                                }
                                .onEnded { _ in })
                        if let point {
                            let x = (CGFloat(point.x) + 0.5) / CGFloat(result.residual.width) * geometry.size.width
                            let y = (CGFloat(point.y) + 0.5) / CGFloat(result.residual.height) * geometry.size.height
                            Image(systemName: "plus.circle")
                                .font(.title3).foregroundStyle(.white)
                                .shadow(color: .black, radius: 2)
                                .position(x: x, y: y)
                                .allowsHitTesting(false)
                            let width = min(340, max(100, geometry.size.width - 12))
                            let height = min(330, max(170, geometry.size.height - 12))
                            let preferredY = y > geometry.size.height / 2 ? y - height / 2 - 26 : y + height / 2 + 26
                            ResidualProbePanel(point: point, sample: sample?.point == point ? sample : nil,
                                error: error, method: visualization.method, imageWidth: result.residual.width, imageHeight: result.residual.height,
                                close: { self.point = nil; sample = nil; error = nil })
                                .frame(width: width, height: height)
                                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(.secondary.opacity(0.3)))
                                .shadow(radius: 5)
                                .position(x: min(max(width / 2 + 6, x), max(width / 2 + 6, geometry.size.width - width / 2 - 6)),
                                          y: min(max(height / 2 + 6, preferredY), max(height / 2 + 6, geometry.size.height - height / 2 - 6)))

                        }
                    }
                }
            }
            .task(id: point) {
                guard let point else { return }
                sample = nil; error = nil
                do {
                    // Coalesce fast finger movement; crop decoding runs off the UI actor.
                    try await Task.sleep(for: .milliseconds(45))
                    let worker = Task.detached(priority: .userInitiated) {
                        try ResidualProbeSampler.sample(point: point, original: original, actual: actual, result: result, displayedMap: visualization.map)
                    }
                    let value = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                    try Task.checkCancellation()
                    sample = value
                } catch is CancellationError { }
                catch { self.error = error.localizedDescription }
            }
    }
}

private struct ResidualProbePanel: View {
    let point: ResidualProbePoint
    let sample: ResidualProbeSample?
    let error: String?
    let method: ResidualMethod
    let imageWidth: Int
    let imageHeight: Int
    let close: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text("残差取样").font(.caption.bold())
                Spacer()
                Button("关闭", systemImage: "xmark.circle.fill", action: close)
                    .labelStyle(.iconOnly).accessibilityLabel("关闭残差取样")
                    .frame(minWidth: 36, minHeight: 36)
            }
            Text("长按并拖动重新采样，松手后可滚动查看。")
                .font(.caption2).foregroundStyle(.secondary)
            ScrollView { details }
        }.padding(10)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("像素 (\(point.x), \(point.y)) · 左上角为原点").font(.caption.bold())
            Text(String(format: "位置 %.2f%% / %.2f%% · %d × %d 像素", (Float(point.x) + 0.5) / Float(imageWidth) * 100,
                        (Float(point.y) + 0.5) / Float(imageHeight) * 100, imageWidth, imageHeight))
            if let sample {
                Text(method.title + String(format: "：%.6f", sample.displayedValue)).bold()
                Text(String(format: "RGBA 平均绝对误差 %.6f", sample.rgbaMAE))
                Text(String(format: "本点 RGB 平均绝对误差 %.6f · 均方误差 %.6f", sample.rgbMAE, sample.rgbMSE))
                Divider()
                Text("通道顺序：红 / 绿 / 蓝 / 透明度（0…255）")
                Text("原图：" + channels(sample.original))
                Text("实际：" + channels(sample.actual))
                Text("重建：" + channels(sample.reconstructed))
                Text("差值（重建−实际）：" + (0..<4).map { String(format: "%+d", Int(sample.reconstructed[$0]) - Int(sample.actual[$0])) }.joined(separator: " / "))
                Text(String(format: "原图→实际 RGB 误差 %.6f", sample.baselineRGBMAE))
                if sample.baselineRGBMAE > 0 {
                    Text(String(format: "本点相对原图改善 %.1f%%（负数表示更差）", (1 - sample.rgbMAE / sample.baselineRGBMAE) * 100))
                }
                Divider()
                Text("邻域 \(sample.localWidth) × \(sample.localHeight)（边缘裁切）")
                Text(String(format: "当前方式均值 %.6f · 最大值 %.6f", sample.localDisplayedMean, sample.localDisplayedMaximum))
                Text(String(format: "RGB 平均绝对误差 %.6f · 均方误差 %.6f", sample.localRGBMAE, sample.localRGBMSE))
                Text(String(format: "RGBA 平均绝对误差 %.6f · 最大点残差 %.6f", sample.localRGBAMAE, sample.localMaximum))
                Divider()
                if sample.layers.isEmpty { Text("该点未应用图层，保留原图。") }
                else { ForEach(sample.layers, id: \.self) { Text($0) } }
                Text("标准色域预乘通道；误差范围 0…1，非效果概率。")
                    .foregroundStyle(.secondary)
            } else if let error { Text(error).foregroundStyle(.red) }
            else { ProgressView("正在采样…") }
        }.font(.caption2.monospacedDigit()).frame(maxWidth: .infinity, alignment: .leading)
    }
    private func channels(_ bytes: [UInt8]) -> String { bytes.map { String($0) }.joined(separator: " / ") }
}
