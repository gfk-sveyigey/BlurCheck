import Foundation

/// Engineering evidence, not calibrated probability. No detector is a prerequisite
/// for another; unavailable frequency blocks are neither a vote nor a veto.
enum ModelAcceptance {
    static func supports(residuals: ModelResiduals, baseline: ModelResiduals, modelEvidence: Bool) -> Bool {
        let improvement = 1 - residuals.combined / max(0.000001, baseline.combined)
        return modelEvidence && improvement > 0.30 && acceptable(residuals)
    }
    static func acceptable(_ residuals: ModelResiduals) -> Bool {
        residuals.mae < 0.045 && residuals.edge < 0.09 && residuals.structural < 0.18 &&
            residuals.frequency < 0.18 && residuals.texture < 0.25
    }
    static func rejectionSummary(candidate: EffectCandidate) -> String {
        var reasons = [String]()
        if candidate.improvementOverOriginal <= 0.30 { reasons.append("相对未处理基线改善不足") }
        if candidate.residuals.mae >= 0.045 { reasons.append("颜色重建误差偏大") }
        if candidate.residuals.edge >= 0.09 { reasons.append("边缘重建不匹配") }
        if candidate.residuals.structural >= 0.18 { reasons.append("结构重建不匹配") }
        if candidate.residuals.texture >= 0.25 { reasons.append("纹理重建不匹配") }
        if candidate.residuals.frequency >= 0.18 { reasons.append("频域重建不匹配") }
        if reasons.isEmpty && !candidate.supported { reasons.append("模型专属证据或可辨识性不足") }
        return reasons.joined(separator: "；")
    }
}
