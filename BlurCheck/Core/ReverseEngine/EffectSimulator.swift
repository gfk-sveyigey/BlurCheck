import Foundation

/// Candidate fitting uses the measured change support. Reconstruction intentionally
/// uses explicit geometric regions instead, so it cannot copy Actual Processed.
enum EffectSimulator {
    static func render(_ parameters: EffectParameters, input: DetectorInput) throws -> AnalysisRaster {
        let rendered = try EffectRenderer.render(source: input.originalImage, bounds: input.region.bounds, parameters: parameters)
        var bytes = rendered.rgba
        for i in input.support.indices where !input.support[i] {
            if i % 4096 == 0 { try Task.checkCancellation() }
            for c in 0..<4 { bytes[i * 4 + c] = input.original.rgba[i * 4 + c] }
        }
        return try AnalysisRaster(width: rendered.width, height: rendered.height, rgba: bytes)
    }
}
