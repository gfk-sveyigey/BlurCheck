import Foundation
import CoreGraphics

/// Bounded multi-start beam search + alternating joint parameter/footprint descent.
/// All acceptance decisions use simulated compositions, never difference magnitude alone.
enum JointInferenceEngine {
    static func infer(input: DetectorInput, singles: [EffectCandidate], search: ReverseSearchConfiguration) throws -> JointSearchReport {
        let settings = search.joint
        guard settings.enabled else { return report("联合推断已关闭。") }
        guard settings.isValid else { throw DifferenceError.invalidRaster }
        do {
            try AnalysisMemoryBudget.device.validate(width: input.originalImage.width, height: input.originalImage.height, bytesPerPixel: 96)
        } catch is AnalysisResourceError {
            return report("联合推断需要完整图像上下文，当前资源预算不足；仅保留单效果候选，未执行联合搜索。")
        }
        let context = try JointEvaluation(input: input, configuration: settings, enabledEffects: search.enabledEffects)
        guard context.fitSupport.filter({ $0 }).count >= 32, context.validationSupport.filter({ $0 }).count >= 16 else {
            return report("联合推断的拟合/空间复核像素不足，不能确认叠加。")
        }
        guard context.baseline.fit.mae > 0 || context.baseline.validation.mae > 0 else {
            return report("所选范围内没有可建模的颜色变化，未追加效果层。")
        }
        let seeds = try JointHypotheses.parameterSeeds(input: input, singles: singles, configuration: search)
        var singleFits = [JointFit]()
        for parameters in seeds {
            if let fit = try context.evaluate([InferredEffectStep(parameters: parameters)]) { singleFits.append(fit) }
        }
        singleFits.sort { $0.objective < $1.objective }
        guard !singleFits.isEmpty else { return report("没有可评价的基线模型。") }
        if input.smallDifferencePolicy.ignoresSmallDifferences, let exact = singleFits.first, exact.fit.combined < 0.001, exact.validation.combined < 0.001 {
            return JointSearchReport(candidates: [], evaluations: context.evaluations, budgetExhausted: false,
                message: "完整几何范围已有近零残差单效果解释，未追加层；不能排除可产生相同输出的隐藏叠加。")
        }
        let footprints = try JointHypotheses.footprints(context: context, singleFits: singleFits)
        var starts = singleFits
        for footprint in footprints.dropFirst() {
            for kind in EffectKind.allCases {
                guard let single = singleFits.first(where: { $0.steps[0].parameters.kind == kind }) else { continue }
                if let fit = try context.evaluate([InferredEffectStep(parameters: single.steps[0].parameters, footprint: footprint)]) { starts.append(fit) }
            }
        }
        // Refit single-effect local masks too; otherwise a two-layer model could
        // beat only a deliberately weak whole-region single-effect baseline.
        for footprint in footprints.dropFirst() {
            for solid in [false, true] {
                guard search.enabledEffects.contains(solid ? .solidMask : .alphaMask) else { continue }
                if let overlay = try JointHypotheses.overlayProposal(prefix: input.original, input: input,
                    support: context.fitSupport, footprint: footprint, solid: solid, limits: search.alpha),
                   let fit = try context.evaluate([InferredEffectStep(parameters: overlay, footprint: footprint)]) { starts.append(fit) }
            }
        }
        let singleOptimizationLimit = Int(Float(settings.maximumEvaluations) * 0.20)
        let singleSeeds = diverse(starts, width: 2)
        for (index, seed) in singleSeeds.enumerated() {
            let remaining = max(0, singleOptimizationLimit - context.evaluations)
            let limit = context.evaluations + remaining / (singleSeeds.count - index)
            starts.append(try JointParameterOptimizer.optimize(seed, context: context, search: search, evaluationLimit: limit))
        }
        let bestSingle = starts.min(by: { $0.objective < $1.objective })!
        var beam = diverse(starts, width: settings.beamWidth)
        var finalists = [JointFit]()
        var initialErrors = [String: Float]()
        var stageBudgetLimited = false
        for operationCount in 2...settings.maximumTotalEffects {
            let generationCount = Float(settings.maximumTotalEffects - 1)
            let generation = Float(operationCount - 1)
            let expansionLimit = Int(Float(settings.maximumEvaluations) * (0.20 + 0.65 * (generation - 0.45) / generationCount))
            var expanded = [JointFit]()
            var proposals = [[[InferredEffectStep]]]()
            for parent in beam {
                proposals.append(try JointLayerProposals.extensions(of: parent, context: context, seeds: seeds, footprints: footprints, search: search))
            }
            // Round-robin parents: a single promising prefix cannot consume the
            // whole structural budget before alternative order/groupings are seen.
            let count = proposals.map(\.count).max() ?? 0
            outer: for rank in 0..<count {
                for options in proposals where rank < options.count {
                    try Task.checkCancellation()
                    if context.evaluations >= expansionLimit { stageBudgetLimited = true; break outer }
                    if let trial = try context.evaluate(options[rank]) { expanded.append(trial) }
                }
            }
            if expanded.isEmpty { break }
            expanded.sort { $0.objective < $1.objective }
            let optimizationLimit = Int(Float(settings.maximumEvaluations) * (0.20 + 0.65 * generation / generationCount))
            var optimized = Array(expanded.prefix(settings.beamWidth))
            let refinementSeeds = diverse(expanded, width: 2)
            for (index, initial) in refinementSeeds.enumerated() {
                let remaining = max(0, optimizationLimit - context.evaluations)
                let limit = context.evaluations + remaining / (refinementSeeds.count - index)
                let best = try JointParameterOptimizer.optimize(initial, context: context, search: search, evaluationLimit: limit)
                if context.evaluations >= optimizationLimit { stageBudgetLimited = true }
                optimized.append(best)
                initialErrors[key(best.steps)] = initial.fit.combined
            }
            beam = diverse(optimized, width: settings.beamWidth)
            finalists += beam
        }
        finalists.sort { $0.objective < $1.objective }
        var unique = [JointFit]()
        for fit in finalists where !unique.contains(where: { $0.steps == fit.steps }) {
            unique.append(fit)
            if unique.count == 4 { break }
        }
        var candidates = [JointEffectCandidate]()
        for fit in unique {
            try Task.checkCancellation()
            var minimumGain = Float.greatestFiniteMagnitude
            var completeAblation = true
            var ablations = [[InferredEffectStep]]()
            for index in fit.steps.indices {
                var removedLayer = fit.steps; removedLayer.remove(at: index); ablations.append(removedLayer)
                for effectIndex in fit.steps[index].effects.indices {
                    var reduced = fit.steps, effects = reduced[index].effects
                    effects.remove(at: effectIndex)
                    if effects.isEmpty { reduced.remove(at: index) }
                    else { reduced[index].effects = effects }
                    if !ablations.contains(reduced) { ablations.append(reduced) }
                }
            }
            for reduced in ablations {
                let ablated: JointFit?
                if reduced.isEmpty { ablated = context.baseline }
                else { ablated = try context.evaluate(reduced) }
                guard let ablated else { completeAblation = false; break }
                minimumGain = min(minimumGain, min(ablated.fit.combined - fit.fit.combined,
                    ablated.validation.combined - fit.validation.combined))
            }
            if !completeAblation { minimumGain = 0 }
            let gain = bestSingle.fit.combined - fit.fit.combined
            let validationGain = bestSingle.validation.combined - fit.validation.combined
            let improvement = 1 - fit.fit.combined / max(0.000001, context.baseline.fit.combined)
            let validationImprovement = 1 - fit.validation.combined / max(0.000001, context.baseline.validation.combined)
            let minimumGainRequired = settings.minimumSingleGain * context.evidenceScale
            let supported = completeAblation && minimumGain > 0.001 * context.evidenceScale && gain > minimumGainRequired &&
                validationGain > minimumGainRequired && improvement > 0.30 && validationImprovement > 0.25 &&
                fit.objective + minimumGainRequired < bestSingle.objective && acceptable(fit.fit) && acceptable(fit.validation)
            let full = try context.fullResiduals(fit.steps)
            let trace = OptimizationTrace(initialError: initialErrors[key(fit.steps)] ?? fit.fit.combined,
                finalError: fit.fit.combined, evaluations: context.evaluations,
                searchDescription: "最多 \(settings.maximumDepth) 层，每层最多 \(settings.maximumEffectsPerLayer) 个效果，总计最多 \(settings.maximumTotalEffects) 个；搜索预算 \(settings.maximumEvaluations)。",
                atSearchBoundary: atBoundary(fit.steps, search: search), nearOptimalRange: nil)
            let evidence = [
                String(format: "对未处理基线改善 %.1f%%；相对最优已评估单效果误差降低 %.5f", improvement * 100, gain),
                String(format: "空间复核相对单效果降低 %.5f；最小图层/效果消融收益 %.5f", validationGain, minimumGain),
                String(format: "复杂度惩罚 %.5f；排序目标 %.5f；最小改善要求 %.6f", fit.penalty, fit.objective, minimumGainRequired),
                "按几何范围真实逐层渲染；细化优化使用拟合块；种子/范围可使用整个观测，空间复核不是独立验证或统计置信度。",
                "矩形范围由多特征残差提出后继续优化，不会把用户整体选区拆为独立效果结论。",
                "有限预算的局部搜索不能保证全局最优，近似可交换或被后续覆盖的效果不具唯一可辨识性。"
            ]
            candidates.append(JointEffectCandidate(steps: fit.steps, residuals: fit.fit, validationResiduals: fit.validation,
                fullRegionResiduals: full, penalizedError: fit.objective, improvementOverOriginal: improvement,
                improvementOverSingle: gain, minimumAblationGain: minimumGain, supported: supported,
                evidence: evidence, optimization: trace))
        }
        let budgetLimited = stageBudgetLimited || context.exhausted
        return JointSearchReport(candidates: candidates, evaluations: context.evaluations, budgetExhausted: budgetLimited,
            message: "已评价 \(context.evaluations) 个真实顺序模型；" + (budgetLimited ? "搜索受预算限制，未穷举。" : "已完成配置内的有限结构搜索与局部优化，非穷举。"))
    }

    private static func report(_ message: String) -> JointSearchReport {
        JointSearchReport(candidates: [], evaluations: 0, budgetExhausted: false, message: message)
    }
    private static func acceptable(_ error: ModelResiduals) -> Bool {
        ModelAcceptance.acceptable(error)
    }
    private static func diverse(_ fits: [JointFit], width: Int) -> [JointFit] {
        let sorted = fits.sorted { $0.objective < $1.objective }
        var result = [JointFit](), firstKinds = Set<EffectKind>(), signatures = Set<String>()
        func signature(_ fit: JointFit) -> String {
            fit.steps.map { $0.effects.map { $0.kind.rawValue }.joined(separator: "+") + ($0.footprint == nil ? ":whole" : ":local") }.joined(separator: ">")
        }
        for fit in sorted {
            guard let kind = fit.steps.first?.effects.first?.kind, firstKinds.insert(kind).inserted else { continue }
            result.append(fit); signatures.insert(signature(fit))
            if result.count == width { return result }
        }
        for fit in sorted where signatures.insert(signature(fit)).inserted {
            result.append(fit)
            if result.count == width { break }
        }
        return result
    }
    private static func key(_ steps: [InferredEffectStep]) -> String { String(reflecting: steps) }
    private static func atBoundary(_ steps: [InferredEffectStep], search: ReverseSearchConfiguration) -> Bool {
        steps.contains { step in
            step.effects.contains { parameters in
            switch parameters {
            case let .gaussian(r): return r <= search.gaussianRadius.lowerBound + 0.01 || r >= search.gaussianRadius.upperBound - 0.01
            case let .alpha(_, a): return a <= search.alpha.lowerBound + 0.001 || a >= search.alpha.upperBound - 0.001
            case let .pixelation(b, _, _): return b == search.pixelationBlocks.lowerBound || b == search.pixelationBlocks.upperBound
            case let .gradientBlur(p): return max(p.startRadius, p.endRadius) >= search.gaussianRadius.upperBound
            case .solid, .gradient: return false
            }
            }
        }
    }
}
