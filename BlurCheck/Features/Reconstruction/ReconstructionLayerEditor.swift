import SwiftUI

struct ReconstructionLayerEditor: View {
    let number: Int
    @Binding var layer: InferredEffectStep
    let candidates: [EffectCandidate]
    let canMoveUp: Bool
    let canMoveDown: Bool
    let moveUp: () -> Void
    let moveDown: () -> Void
    let remove: () -> Void

    @State private var showManualEditor = false
    @State private var editingIndex: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("图层 \(number) · \(layer.effects.count) 个效果").font(.subheadline.bold())
                Spacer()
                Menu {
                    Button("手动添加效果（含渐变）") { editingIndex = nil; showManualEditor = true }
                    Menu("从分析候选添加效果") {
                        ForEach(candidates) { candidate in
                            Button(candidate.parameters.kind.title + " · " + candidate.parameters.description + (candidate.supported ? "" : "（未通过检查）")) {
                                layer.effects += [candidate.parameters]
                            }
                        }
                    }.disabled(candidates.isEmpty)
                    Button("提高图层不透明度") { layer.opacity = min(1, layer.opacity + 0.1) }
                    Button("降低图层不透明度") { layer.opacity = max(0.02, layer.opacity - 0.1) }
                    if canMoveUp { Button("上移图层", systemImage: "arrow.up", action: moveUp) }
                    if canMoveDown { Button("下移图层", systemImage: "arrow.down", action: moveDown) }
                    Button("删除图层", systemImage: "trash", role: .destructive, action: remove)
                } label: { Image(systemName: "ellipsis").frame(minWidth: 44, minHeight: 44).accessibilityLabel("图层 \(number) 操作") }
            }
            Text(String(format: "图层不透明度 %.3f%%；", layer.opacity * 100) + (layer.footprint == nil ? "作用于整个选区" : "作用于推断的内部矩形"))
                .font(.caption).foregroundStyle(.secondary)
            NumericParameterControl(title: "图层不透明度（%）", value: $layer.opacity, range: 0.02...1, displayScale: 100)
            ForEach(Array(layer.effects.enumerated()), id: \.offset) { index, effect in
                effectRow(index: index, effect: effect)
            }
        }.padding(10).background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
        .sheet(isPresented: $showManualEditor) {
            ManualEffectEditor(initial: editingIndex.flatMap { layer.effects.indices.contains($0) ? layer.effects[$0] : nil }) { parameters in
                var effects = layer.effects
                if let index = editingIndex, effects.indices.contains(index) { effects[index] = parameters }
                else { effects.append(parameters) }
                layer.effects = effects
            }
        }
    }

    private func effectRow(index: Int, effect: EffectParameters) -> some View {
        HStack(alignment: .top) {
            Text("\(index + 1). \(effect.kind.title) · \(effect.description)").font(.caption)
            Spacer()
            Menu {
                Button("编辑参数") { editingIndex = index; showManualEditor = true }
                if index > 0 { Button("上移效果") { reorder(index, to: index - 1) } }
                if index + 1 < layer.effects.count { Button("下移效果") { reorder(index, to: index + 1) } }
                if layer.effects.count > 1 {
                    Button("移除效果", role: .destructive) {
                        var effects = layer.effects
                        guard effects.indices.contains(index), effects.count > 1 else { return }
                        effects.remove(at: index); layer.effects = effects
                    }
                }
            } label: { Image(systemName: "ellipsis.circle").accessibilityLabel("层内效果 \(index + 1) 操作") }
        }
    }
    private func reorder(_ from: Int, to: Int) {
        var effects = layer.effects
        guard effects.indices.contains(from), effects.indices.contains(to) else { return }
        effects.swapAt(from, to); layer.effects = effects
    }
}
