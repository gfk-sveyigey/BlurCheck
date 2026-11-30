import SwiftUI

/// User-entered reconstruction parameters, never detector output.
struct ManualEffectEditor: View {
    @Environment(\.dismiss) private var dismiss
    let initial: EffectParameters?
    let save: (EffectParameters) -> Void
    @State private var kind = EffectKind.gradientMask
    @State private var radius: Float = 10
    @State private var endRadius: Float = 20
    @State private var blockSize = 12
    @State private var red: Float = 0
    @State private var green: Float = 0
    @State private var blue: Float = 0
    @State private var endRed: Float = 1
    @State private var endGreen: Float = 1
    @State private var endBlue: Float = 1
    @State private var opacity: Float = 0.5
    @State private var endOpacity: Float = 0
    @State private var curve = GradientCurve()
    @State private var radial = false
    @State private var angle: Float = 0
    @State private var start: Float = 0
    @State private var end: Float = 1
    @State private var centerX: Float = 0.5
    @State private var centerY: Float = 0.5
    @State private var gradientRadius: Float = 1
    @State private var offsetX = 0
    @State private var offsetY = 0

    private var parameters: EffectParameters {
        let color = EffectColor(red: red, green: green, blue: blue)
        switch kind {
        case .gaussianBlur: return .gaussian(radius: radius)
        case .solidMask: return .solid(color: color)
        case .alphaMask: return .alpha(color: color, opacity: opacity)
        case .pixelation: return .pixelation(blockSize: blockSize, offsetX: min(offsetX, blockSize - 1), offsetY: min(offsetY, blockSize - 1))
        case .gradientBlur:
            let geometry: GradientGeometry = radial ? .radial(center: CGPoint(x: CGFloat(centerX), y: CGFloat(centerY)), radius: gradientRadius) : .linear(angle: angle * .pi / 180, start: start, end: end)
            return .gradientBlur(GradientBlurParameters(geometry: geometry, startRadius: radius, endRadius: endRadius, curve: curve))
        case .gradientMask:
            let geometry: GradientGeometry = radial ? .radial(center: CGPoint(x: CGFloat(centerX), y: CGFloat(centerY)), radius: gradientRadius) : .linear(angle: angle * .pi / 180, start: start, end: end)
            return .gradient(GradientMaskParameters(geometry: geometry, startColor: color,
                endColor: EffectColor(red: endRed, green: endGreen, blue: endBlue), startOpacity: opacity, endOpacity: endOpacity, curve: curve))
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("这里的初始值仅供手动试验，不是识别结果。保存后会自动更新重建图和残差，请检查模拟误差。")
                    Picker("效果", selection: $kind) {
                        ForEach(EffectKind.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                }
                if kind == .gaussianBlur { Section("模糊") { value("半径（像素）", $radius, 0.1...512) } }
                if kind == .pixelation {
                    Section("马赛克") {
                        Stepper("块大小：\(blockSize) 像素", value: $blockSize, in: 2...512)
                        Text("块大小和偏移单位为像素；偏移必须小于块大小。")
                            .font(.caption).foregroundStyle(.secondary)
                        Stepper("横向偏移：\(min(offsetX, blockSize - 1))", value: $offsetX, in: 0...(blockSize - 1))
                        Stepper("纵向偏移：\(min(offsetY, blockSize - 1))", value: $offsetY, in: 0...(blockSize - 1))
                    }
                }
                if kind == .solidMask || kind == .alphaMask || kind == .gradientMask {
                    Section(kind == .gradientMask ? "起点颜色与不透明度" : "遮罩颜色") {
                        colorValue("红", $red); colorValue("绿", $green); colorValue("蓝", $blue)
                        if kind != .solidMask { percent("不透明度", $opacity) }
                    }
                }
                if kind == .gradientBlur {
                    Section("渐变模糊半径") {
                        value("起点半径（像素）", $radius, 0...512)
                        value("终点半径（像素）", $endRadius, 0...512)
                        Text("半径随位置变化，采用固定高斯尺度空间插值近似；不保证复现其他软件的可变核算法。")
                    }
                }
                if kind == .gradientMask {
                    Section("终点颜色与不透明度") {
                        colorValue("红", $endRed); colorValue("绿", $endGreen); colorValue("蓝", $endBlue)
                        percent("不透明度", $endOpacity)
                    }
                }
                if kind == .gradientMask || kind == .gradientBlur {
                    Section("渐变曲线") {
                        Picker("曲线", selection: $curve.kind) {
                            ForEach(GradientCurveKind.allCases) { Text($0.title).tag($0) }
                        }
                        if curve.kind == .power { value("幂指数", $curve.exponent, 0.1...10) }
                        GradientCurvePreview(curve: curve)
                        Text("曲线控制位置到颜色、不透明度或模糊半径的变化速度；两端值保持不变。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Section("渐变形状") {
                        Toggle("径向渐变", isOn: $radial)
                        if radial {
                            percent("中心横坐标", $centerX); percent("中心纵坐标", $centerY)
                            NumericParameterControl(title: "半径（区域高度 %）", value: $gradientRadius, range: 0.02...8, displayScale: 100)
                        } else {
                            value("方向（度）", $angle, -180...180)
                            percent("起点位置", $start); percent("终点位置", $end)
                            if end - start < 0.001 { Text("终点必须比起点至少大 0.1 个百分点。").foregroundStyle(.red) }
                        }
                        Text("支持直线或径向几何及所选曲线；暂不支持自由控制点和多色标。")
                    }
                }
            }
            .navigationTitle(initial == nil ? "手动添加效果" : "手动编辑参数")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save(parameters); dismiss() }.disabled(!parameters.isValid)
                }
            }
        }
        .onAppear { load() }
        .onChange(of: blockSize) { _, size in
            offsetX = min(offsetX, size - 1); offsetY = min(offsetY, size - 1)
        }
    }

    private func value(_ title: String, _ binding: Binding<Float>, _ range: ClosedRange<Float> = 0...1) -> some View {
        NumericParameterControl(title: title, value: binding, range: range)
    }
    private func colorValue(_ title: String, _ binding: Binding<Float>) -> some View {
        NumericParameterControl(title: title + "（0…255）", value: binding, displayScale: 255)
    }
    private func percent(_ title: String, _ binding: Binding<Float>) -> some View {
        NumericParameterControl(title: title + "（%）", value: binding, displayScale: 100)
    }
    private func loadColor(_ color: EffectColor) { red = color.red; green = color.green; blue = color.blue }
    private func load() {
        guard let initial else { return }
        kind = initial.kind
        switch initial {
        case let .gaussian(r): radius = r
        case let .solid(c): loadColor(c)
        case let .alpha(c, a): loadColor(c); opacity = a
        case let .pixelation(size, x, y): blockSize = size; offsetX = x; offsetY = y
        case let .gradientBlur(p):
            radius = p.startRadius; endRadius = p.endRadius; curve = p.curve
            loadGeometry(p.geometry)
        case let .gradient(p):
            curve = p.curve
            loadColor(p.startColor); opacity = p.startOpacity; endOpacity = p.endOpacity
            endRed = p.endColor.red; endGreen = p.endColor.green; endBlue = p.endColor.blue
            loadGeometry(p.geometry)
        }
    }

    private func loadGeometry(_ geometry: GradientGeometry) {
        switch geometry {
        case let .linear(a, s, e): radial = false; angle = (a * 180 / .pi + 540).truncatingRemainder(dividingBy: 360) - 180; start = s; end = e
        case let .radial(c, r): radial = true; centerX = Float(c.x); centerY = Float(c.y); gradientRadius = r
        }
    }
}
