import SwiftUI

/// A region contains layers; a layer contains ordered effects and a group opacity.
struct ReconstructionRecipeEditor: View {
    let analyses: [RegionEffectAnalysis]
    @Binding var recipes: [UUID: [InferredEffectStep]]

    @State private var manualRegion: UUID?
    @State private var showManualEditor = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(analyses.enumerated()), id: \.element.id) { regionIndex, analysis in
                VStack(alignment: .leading, spacing: 12) {
                    Text(analysis.isManualReconstructionRegion ? "手动区域 \(regionIndex + 1)" : "区域 \(regionIndex + 1) · \(analysis.conclusion.description)").font(.headline)
                    let layers = recipes[analysis.id] ?? []
                    ForEach(Array(layers.enumerated()), id: \.offset) { layerIndex, layer in
                        ReconstructionLayerEditor(number: layerIndex + 1,
                            layer: binding(analysis.id, index: layerIndex, fallback: layer), candidates: analysis.candidates,
                            canMoveUp: layerIndex > 0, canMoveDown: layerIndex + 1 < layers.count,
                            moveUp: { var values = layers; values.swapAt(layerIndex, layerIndex - 1); recipes[analysis.id] = values },
                            moveDown: { var values = layers; values.swapAt(layerIndex, layerIndex + 1); recipes[analysis.id] = values },
                            remove: { var values = layers; values.remove(at: layerIndex); recipes[analysis.id] = values })
                    }
                    if layers.isEmpty { Text("跳过此区域，保留原图。").font(.caption).foregroundStyle(.secondary) }
                    Menu("候选方案与新图层") {
                        Button("手动添加效果图层（含渐变）") {
                            manualRegion = analysis.id; showManualEditor = true
                        }
                        if let joint = analysis.jointSearch {
                            Section("使用联合方案（替换当前区域图层）") {
                                ForEach(joint.candidates) { candidate in
                                    Button(candidate.orderDescription + (candidate.supported ? "" : "（未通过检查）")) { recipes[analysis.id] = candidate.steps }
                                }
                            }
                        }
                        Section("从单效果候选新建图层") {
                            ForEach(analysis.candidates) { candidate in
                                Button(candidate.parameters.kind.title + " · " + candidate.parameters.description + (candidate.supported ? "" : "（未通过检查）")) {
                                    recipes[analysis.id, default: []].append(InferredEffectStep(parameters: candidate.parameters))
                                }
                            }
                        }
                    }
                }.padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .sheet(isPresented: $showManualEditor) {
            ManualEffectEditor(initial: nil) { parameters in
                if let id = manualRegion { recipes[id, default: []].append(InferredEffectStep(parameters: parameters)) }
            }
        }
    }

    private func binding(_ id: UUID, index: Int, fallback: InferredEffectStep) -> Binding<InferredEffectStep> {
        Binding(get: {
            guard let layers = recipes[id], layers.indices.contains(index) else { return fallback }
            return layers[index]
        }, set: { value in
            guard var layers = recipes[id], layers.indices.contains(index) else { return }
            layers[index] = value; recipes[id] = layers
        })
    }
}
