import SwiftUI

struct EffectResultsView: View {
    let results: [RegionEffectAnalysis]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("区域级效果候选").font(.title3.bold())
            Text("残差越低代表模型越接近；未经校准，不是置信度或效果概率。")
                .font(.caption).foregroundStyle(.secondary)
            ForEach(Array(results.enumerated()), id: \.element.id) { index, result in
                VStack(alignment: .leading, spacing: 10) {
                    Text("区域 \(index + 1) · \(result.conclusion.description)").font(.headline)
                    if let selection = result.region.selection {
                        Text(selection.partitionMode == .whole ? "手动整体选区 · 未自动分割" : "手动选区内的自动子区域")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Text("有效分析像素：\(result.evaluatedPixels)").font(.caption)
                    Text(result.reason).font(.callout)
                    if !result.detectorDiagnostics.isEmpty {
                        DisclosureGroup("各效果分析依据与未确认原因") {
                            ForEach(result.detectorDiagnostics, id: \.self) { Text($0).font(.caption) }
                        }
                    }
                    if let calibration = result.calibration {
                        Text(String(format: "数据集经验正确率 %.1f%% · 95%% 统计区间 %.1f–%.1f%%",
                            calibration.empiricalAccuracy * 100, calibration.lower95 * 100, calibration.upper95 * 100))
                            .font(.caption)
                        Text("数据集：\(calibration.datasetID) · 域：\(calibration.domain) · 分箱独立图片 \(calibration.independentImageCount) 张")
                            .font(.caption)
                        Text(String(format: "留出验证 %d 张 · 概率均方误差 %.4f · 校准误差 %.4f；不代表单张图片保证。",
                            calibration.heldOutImageCount, calibration.heldOutBrierScore, calibration.heldOutCalibrationError))
                            .font(.caption)
                    } else {
                        Text("统计置信度：未校准（缺少适用且通过留出验证的数据集）。").font(.caption).foregroundStyle(.secondary)
                    }
                    if !result.candidates.contains(where: { $0.parameters.kind == .gradientBlur }) {
                        Text("渐变模糊：未得到可评估候选，可能缺少纹理或有效样本；不能据此认定不存在渐变模糊。重建中可手动试验。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if !result.candidates.contains(where: { $0.parameters.kind == .gradientMask }) {
                        Text("渐变遮罩：未得到可求解候选，不代表不存在渐变。重建中可手动添加两端线性或径向渐变遮罩。渐变模糊采用独立模型分析。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if let joint = result.jointSearch { JointEffectResultsView(report: joint) }
                    ForEach(result.candidates) { candidate in
                        DisclosureGroup {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(candidate.parameters.description)
                                Text(String(format: "模型匹配分数 %.4f（非概率） · 结构相似度 %.4f · 相对基线改善 %.1f%%",
                                    candidate.matchScore, candidate.residuals.ssim, candidate.improvementOverOriginal * 100))
                                if let trace = candidate.optimization {
                                    Text(trace.searchDescription)
                                    Text(String(format: "评估 %d 个参数；优化误差 %.5f → %.5f", trace.evaluations, trace.initialError, trace.finalError))
                                    if let range = trace.nearOptimalRange {
                                        Text(String(format: "近优已评估参数范围 %.4f…%.4f（非置信区间）", range.lowerBound, range.upperBound))
                                    }
                                    if trace.atSearchBoundary { Text("最优参数位于搜索边界，可能需要扩展搜索范围。") }
                                }
                                Text(candidate.supported ? "满足当前模型检查" : "未满足模型检查，仅供比较")
                                Text(String(format: "平均绝对误差 %.4f · 均方误差 %.5f · 结构残差 %.4f", candidate.residuals.mae, candidate.residuals.mse, candidate.residuals.structural))
                                Text(String(format: "颜色 %.4f · 边缘 %.4f · 纹理 %.4f · 频率 %.4f", candidate.residuals.color, candidate.residuals.edge, candidate.residuals.texture, candidate.residuals.frequency))
                                ForEach(candidate.evidence, id: \.self) { Text($0) }
                            }.font(.caption).padding(.vertical, 6)
                        } label: {
                            Text(candidate.parameters.kind.title + String(format: " · 模型误差 %.4f", candidate.residuals.combined))
                                .font(.subheadline)
                        }
                    }
                }.padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }
}
