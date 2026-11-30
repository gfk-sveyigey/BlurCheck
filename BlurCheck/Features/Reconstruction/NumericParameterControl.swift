import SwiftUI

/// Slider and validated text entry share one parameter. Invalid / incomplete text
/// stays local; it never reaches rendering. Committing clamps to the shown bounds.
struct NumericParameterControl: View {
    let title: String
    @Binding var value: Float
    var range: ClosedRange<Float> = 0...1
    var displayScale: Float = 1
    var fractionDigits = 6
    private var displayedRange: ClosedRange<Float> { (range.lowerBound * displayScale)...(range.upperBound * displayScale) }
    private var displayedValue: Binding<Float> {
        Binding(get: { value * displayScale }, set: { value = min(range.upperBound, max(range.lowerBound, $0 / displayScale)) })
    }
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                TextField(title, text: $text)
                    .multilineTextAlignment(.trailing)
                    .keyboardType(.numbersAndPunctuation)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 110)
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit { commit(); focused = false }
                    .accessibilityLabel(title + "，手动输入")
            }
            Slider(value: displayedValue, in: displayedRange, onEditingChanged: { editing in
                if editing { commit(); focused = false }
            }).accessibilityLabel(title)
            if focused {
                Text(String(format: "范围 %.3f…%.3f，超出范围会自动限制；无效输入恢复原值。", displayedRange.lowerBound, displayedRange.upperBound))
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .onAppear { refresh() }
        .onChange(of: text) { _, input in
            // Publish bounded values while typing. Incomplete signs or overflow
            // remain local and cannot enter the reconstruction model.
            if focused, let parsed = parse(input) { value = min(range.upperBound, max(range.lowerBound, parsed / displayScale)) }
        }
        .onChange(of: value) { _, _ in if !focused { refresh() } }
        .onChange(of: focused) { _, active in if !active { commit() } }
    }
    private func parse(_ input: String) -> Float? {
        let formatter = NumberFormatter()
        formatter.locale = .current; formatter.numberStyle = .decimal
        // Float parses signs and exponent notation strictly; allow localized
        // decimal separators without accepting trailing junk.
        let normalized = input.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: formatter.decimalSeparator ?? ".", with: ".")
        guard let result = Float(normalized), result.isFinite else { return nil }
        return result
    }
    private func commit() {
        if let parsed = parse(text) { value = min(range.upperBound, max(range.lowerBound, parsed / displayScale)) }
        refresh()
    }
    private func refresh() {
        text = (value * displayScale).formatted(.number.precision(.fractionLength(0...fractionDigits)).grouping(.never))
    }
}

struct GradientCurvePreview: View {
    let curve: GradientCurve
    var body: some View {
        Canvas { context, size in
            var path = Path()
            for index in 0...100 {
                let t = Float(index) / 100
                let point = CGPoint(x: CGFloat(t) * size.width, y: (1 - CGFloat(curve.value(at: t))) * size.height)
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            context.stroke(path, with: .color(.accentColor), lineWidth: 2)
        }
        .frame(height: 90).padding(8)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityLabel("渐变曲线：" + curve.description + "，横轴位置，纵轴效果进度")
    }
}
