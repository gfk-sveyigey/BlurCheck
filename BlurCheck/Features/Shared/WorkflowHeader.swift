import SwiftUI

enum WorkflowStage: Int, CaseIterable, Identifiable {
    case importing, analysis, reconstruction
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .importing: return "导入图片"
        case .analysis: return "效果分析"
        case .reconstruction: return "重建验证"
        }
    }
}

/// Comparison is intentionally absent: it is a tool available at every stage.
struct WorkflowHeader: View {
    let stage: WorkflowStage
    var body: some View {
        HStack(spacing: 10) {
            ForEach(WorkflowStage.allCases) { item in
                if item != .importing {
                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                }
                Text(item.title)
                    .font(.caption.weight(stage == item ? .semibold : .regular))
                    .foregroundStyle(stage == item ? Color.accentColor : Color.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("当前步骤：\(stage.title)。图片对比可随时打开。")
    }
}
