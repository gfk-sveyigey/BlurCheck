import Foundation
import CoreGraphics

enum ReconstructionEngine {
    /// Unknown and ambiguous results are never silently promoted into recipes.
    static func suggestedLayers(from results: [RegionEffectAnalysis]) -> [ReconstructionLayer] {
        results.flatMap { result -> [ReconstructionLayer] in
            if result.conclusion == .compositeCandidate,
               let best = result.jointSearch?.candidates.filter(\.supported).min(by: { $0.penalizedError < $1.penalizedError }) {
                return best.layers(in: result.region)
            }
            guard case let .candidate(kind) = result.conclusion,
                  let candidate = result.candidates.first(where: { $0.supported && $0.parameters.kind == kind }) else { return [] }
            return [ReconstructionLayer(region: result.region, steps: [candidate.parameters])]
        }
    }

    static func reconstruct(original: CGImage, actual: CGImage, layers: [ReconstructionLayer]) throws -> ReconstructionResult {
        guard original.width == actual.width, original.height == actual.height else { throw DifferenceError.sizeMismatch }
        try Task.checkCancellation()
        try AnalysisMemoryBudget.device.validate(width: original.width, height: original.height, bytesPerPixel: layers.contains(where: { $0.opacity < 1 }) ? 96 : 80)
        let rawOriginal = try AnalysisRaster(image: original), rawActual = try AnalysisRaster(image: actual)
        if !layers.isEmpty {
            for i in 0..<(rawOriginal.width * rawOriginal.height) {
                if i % 4096 == 0 { try Task.checkCancellation() }
                guard rawOriginal.rgba[i * 4 + 3] == 255 && rawActual.rgba[i * 4 + 3] == 255 else {
                    throw ReconstructionError.unsupportedTransparency
                }
            }
        }
        // Actual is used only below for evaluation, never by the rendering path.
        let image = try render(original: original, layers: layers)
        let reconstructed = try AnalysisRaster(image: image)
        let support = [Bool](repeating: true, count: rawActual.width * rawActual.height)
        let features = try EffectFeatures.extract(rawActual, support: support)
        let metrics = try ModelEvaluator.residuals(predicted: reconstructed, actual: rawActual,
            support: support, actualFeatures: features)
        let baseline = try ModelEvaluator.residuals(predicted: rawOriginal, actual: rawActual,
            support: support, actualFeatures: features)
        var values = [Float](repeating: 0, count: support.count), alphaSum: Double = 0
        for i in values.indices {
            if i % 4096 == 0 { try Task.checkCancellation() }
            var sum: Float = 0
            for c in 0..<4 {
                let difference = abs(Float(reconstructed.rgba[i * 4 + c]) - Float(rawActual.rgba[i * 4 + c])) / 255
                sum += difference
                if c == 3 { alphaSum += Double(difference) }
            }
            values[i] = sum / 4
        }
        let map = DifferenceMap(width: original.width, height: original.height, values: values)
        return ReconstructionResult(image: image, residual: map, residualImage: try HeatmapRenderer.render(map),
            metrics: metrics, alphaMAE: Float(alphaSum / Double(support.count)), baselineMetrics: baseline, layers: layers)
    }

    /// Layer array order is compositing order. Every step sees the entire current
    /// image as context and writes only its geometric region, including polygons.
    static func render(original: CGImage, layers: [ReconstructionLayer]) throws -> CGImage {
        try Task.checkCancellation()
        try AnalysisMemoryBudget.device.validate(width: original.width, height: original.height, bytesPerPixel: layers.contains(where: { $0.opacity < 1 }) ? 96 : 80)
        let frame = CGRect(x: 0, y: 0, width: original.width, height: original.height)
        var current = original
        for layer in layers {
            try Task.checkCancellation()
            guard !layer.steps.isEmpty, layer.steps.allSatisfy(\.isValid), layer.opacity.isFinite, (0...1).contains(layer.opacity) else { throw ReconstructionError.invalidParameters }
            guard
                  !layer.region.bounds.isNull, !layer.region.bounds.isInfinite,
                  frame.contains(layer.region.bounds), layer.region.bounds.width > 0, layer.region.bounds.height > 0,
                  layer.region.selection?.isValid != false else { throw ReconstructionError.invalidRegion }
            let rect = layer.region.bounds.integral.intersection(frame)
            let layerInput: AnalysisRaster?
            if layer.opacity < 1 { layerInput = try AnalysisRaster(image: current) }
            else { layerInput = nil }
            for step in layer.steps {
                let originalRaster = try AnalysisRaster(image: current)
                // Reject unsupported transparency even when render() is called directly.
                for i in 0..<(originalRaster.width * originalRaster.height) {
                    if i % 4096 == 0 { try Task.checkCancellation() }
                    if originalRaster.rgba[i * 4 + 3] != 255 { throw ReconstructionError.unsupportedTransparency }
                }
                let effect = try EffectRenderer.render(source: current, bounds: rect, parameters: step)
                var bytes = originalRaster.rgba
                for y in 0..<effect.height {
                    if y % 32 == 0 { try Task.checkCancellation() }
                    for x in 0..<effect.width {
                        let gx = Int(rect.minX) + x, gy = Int(rect.minY) + y
                        let point = CGPoint(x: (CGFloat(gx) + 0.5) / CGFloat(original.width), y: (CGFloat(gy) + 0.5) / CGFloat(original.height))
                        if let selection = layer.region.selection, !selection.containsValidated(point) { continue }
                        let destination = (gy * original.width + gx) * 4, source = (y * effect.width + x) * 4
                        for c in 0..<4 { bytes[destination + c] = effect.rgba[source + c] }
                    }
                }
                current = try AnalysisRaster(width: original.width, height: original.height, rgba: bytes).makeImage()
            }
            if let layerInput {
                let output = try AnalysisRaster(image: current)
                var bytes = layerInput.rgba
                for y in Int(rect.minY)..<Int(rect.maxY) {
                    if y % 16 == 0 { try Task.checkCancellation() }
                    for x in Int(rect.minX)..<Int(rect.maxX) {
                        let point = CGPoint(x: (CGFloat(x) + 0.5) / CGFloat(original.width), y: (CGFloat(y) + 0.5) / CGFloat(original.height))
                        if let selection = layer.region.selection, !selection.containsValidated(point) { continue }
                        let i = (y * original.width + x) * 4
                        for c in 0..<4 {
                            bytes[i + c] = UInt8(((1 - layer.opacity) * Float(layerInput.rgba[i + c]) + layer.opacity * Float(output.rgba[i + c])).rounded())
                        }
                    }
                }
                current = try AnalysisRaster(width: original.width, height: original.height, rgba: bytes).makeImage()
            }
        }
        return current
    }
}
