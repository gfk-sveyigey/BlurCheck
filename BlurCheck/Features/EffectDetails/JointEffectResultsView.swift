import SwiftUI

struct JointEffectResultsView: View {
    let report: JointSearchReport
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("联合推断").font(.subheadline.bold())
            Text(report.message).font(.caption).foregroundStyle(.secondary)
            ForEach(report.candidates) { candidate in
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(candidate.steps.enumerated()), id: \.offset) { index, step in
                            Text("图层 \(index + 1)：\(step.description)")
                        }
                        Text(candidate.supported ? "满足联合模型检查（未经统计校准）" : "未通过联合检查，仅供比较")
                        Text(String(format: "拟合 平均绝对误差 %.5f · 结构相似度 %.5f · 边缘 %.5f", candidate.residuals.mae, candidate.residuals.ssim, candidate.residuals.edge))
                        Text(String(format: "空间复核 平均绝对误差 %.5f · 结构相似度 %.5f · 边缘 %.5f", candidate.validationResiduals.mae, candidate.validationResiduals.ssim, candidate.validationResiduals.edge))
                        Text(String(format: "完整区域 平均绝对误差 %.5f · 结构相似度 %.5f · 最小图层与效果消融收益 %.5f", candidate.fullRegionResiduals.mae, candidate.fullRegionResiduals.ssim, candidate.minimumAblationGain))
                        Text(String(format: "优化误差 %.5f → %.5f；匹配分数 %.4f（不是概率）",
                            candidate.optimization.initialError, candidate.optimization.finalError, candidate.matchScore))
                        if candidate.optimization.atSearchBoundary { Text("至少一个参数位于搜索边界，可能需要扩大搜索范围。") }
                        ForEach(candidate.evidence, id: \.self) { Text($0) }
                        Text("空间复核来自同一图片，且种子/范围可能使用全图；不是独立验证、置信度校准或概率。")
                    }.font(.caption).padding(.vertical, 6)
                } label: {
                    Text(candidate.orderDescription + String(format: " · 惩罚后误差 %.5f", candidate.penalizedError))
                        .font(.subheadline)
                }
            }
        }
    }
}
