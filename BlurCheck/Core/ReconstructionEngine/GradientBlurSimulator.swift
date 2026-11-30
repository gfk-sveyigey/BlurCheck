import Foundation
import CoreGraphics

/// Interpolates neighboring Gaussian scale images in variance (r²). The fixed
/// scale lattice keeps the approximation reproducible across search candidates.
/// Uses the full source neighborhood; never reads Actual Processed.
enum GradientBlurSimulator {
    static let scales: [Float] = [0, 0.5, 1, 2, 4, 8, 16, 32, 64, 128, 256, 512]

    static func render(source: CGImage, bounds: CGRect, parameters: GradientBlurParameters) throws -> AnalysisRaster {
        guard parameters.isValid, let crop = source.cropping(to: bounds) else { throw ReconstructionError.invalidParameters }
        let sourceRaster = try AnalysisRaster(image: crop)
        let w = sourceRaster.width, h = sourceRaster.height
        try AnalysisMemoryBudget.device.validate(width: w, height: h, bytesPerPixel: 48)
        let coordinate = parameters.geometry.prepared(width: w, height: h)
        let low = min(parameters.startRadius, parameters.endRadius), high = max(parameters.startRadius, parameters.endRadius)
        let first = scales.lastIndex(where: { $0 <= low }) ?? 0
        let last = scales.firstIndex(where: { $0 >= high }) ?? scales.count - 1
        func image(_ index: Int) throws -> AnalysisRaster {
            try Task.checkCancellation()
            return index == 0 ? sourceRaster : try EffectRenderer.render(source: source, bounds: bounds, parameters: .gaussian(radius: scales[index]))
        }
        var previous = try image(first)
        if first == last { return previous }
        var bytes = sourceRaster.rgba
        for index in (first + 1)...last {
            let current = try image(index)
            let a = scales[index - 1], b = scales[index]
            for y in 0..<h {
                if y % 16 == 0 { try Task.checkCancellation() }
                for x in 0..<w {
                    let t = coordinate.value(x: (Float(x) + 0.5) / Float(w), y: (Float(y) + 0.5) / Float(h))
                    let radius = parameters.radius(at: t)
                    guard radius >= a, radius <= b else { continue }
                    let weight = (radius * radius - a * a) / (b * b - a * a)
                    let i = (y * w + x) * 4
                    for c in 0..<4 {
                        let v = Float(previous.rgba[i + c]) * (1 - weight) + Float(current.rgba[i + c]) * weight
                        bytes[i + c] = UInt8(min(255, max(0, v.rounded())))
                    }
                }
            }
            previous = current
        }
        return try AnalysisRaster(width: w, height: h, rgba: bytes)
    }
}
