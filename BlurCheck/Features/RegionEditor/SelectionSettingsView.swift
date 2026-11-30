import SwiftUI

struct SelectionSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var selections: [ManualSelection]
    @Binding var newRegionMode: RegionPartitionMode
    @Binding var selectedID: UUID?

    var body: some View {
        NavigationStack {
            List {
                Section("新选区默认方式") {
                    Picker("分析方式", selection: $newRegionMode) {
                        ForEach(RegionPartitionMode.allCases) { Text($0.title).tag($0) }
                    }
                    Text("保持整体不会预设效果类型；仅在允许分割时自动寻找内部子区域。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("已有选区（\(selections.count)）") {
                    if selections.isEmpty { Text("尚无选区，请返回图片拖动新建矩形。") }
                    ForEach(Array(selections.enumerated()), id: \.element.id) { index, selection in
                        VStack(alignment: .leading, spacing: 8) {
                            Button {
                                selectedID = selection.id; dismiss()
                            } label: {
                                Label("选区 \(index + 1)", systemImage: selectedID == selection.id ? "checkmark.circle.fill" : "rectangle.dashed")
                            }
                            Picker("分析方式", selection: partitionBinding(selection.id)) {
                                ForEach(RegionPartitionMode.allCases) { Text($0.title).tag($0) }
                            }
                            Button("删除此选区", systemImage: "trash", role: .destructive) { remove(selection.id) }
                        }.swipeActions {
                            Button("删除", role: .destructive) { remove(selection.id) }
                        }
                    }
                }
            }
            .navigationTitle("选区设置").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
    }
    private func remove(_ id: UUID) {
        selections.removeAll { $0.id == id }
        if selectedID == id { selectedID = nil }
    }
    private func partitionBinding(_ id: UUID) -> Binding<RegionPartitionMode> {
        Binding(get: { selections.first { $0.id == id }?.partitionMode ?? .whole }, set: { value in
            guard let index = selections.firstIndex(where: { $0.id == id }) else { return }
            selections[index].partitionMode = value
        })
    }
}

struct EffectAnalysisSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var preferences: AnalysisPreferences
    var body: some View {
        NavigationStack {
            Form {
                Section("叠加分析") {
                    Toggle("多层联合推断", isOn: $preferences.enableJointInference)
                    Text("开启后搜索多个图层及同层多效果组合；关闭后仅评价单效果候选。关闭通常更快，但无法确认叠加处理。手动重建不受此开关限制。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("待分析效果") {
                    ForEach(EffectKind.allCases, id: \.self) { kind in
                        Toggle(kind.title, isOn: Binding(get: { preferences.enabledEffects.contains(kind) }, set: { enabled in
                            if enabled { preferences.enabledEffects.insert(kind) }
                            else { preferences.enabledEffects.remove(kind) }
                        }))
                    }
                }
                Section {
                    Text("关闭的效果不会作为自动识别或联合叠加的候选。重建中仍可手动添加。渐变模糊会保留均匀模糊误差作为内部对照，不将关闭的高斯模糊作为识别结果。")
                    if preferences.enabledEffects.isEmpty { Text("请至少启用一种效果才能开始分析。").foregroundStyle(.red) }
                }.font(.caption)
            }
            .navigationTitle("效果分析设置").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
    }
}
