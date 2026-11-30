import Foundation

/// A spatial radius field, not an opacity blend between sharp and one blurred image.
struct GradientBlurParameters: Equatable, Sendable {
    var geometry: GradientGeometry
    var startRadius: Float
    var endRadius: Float
    var curve = GradientCurve()
    var isValid: Bool {
        geometry.isValid && curve.isValid && [startRadius, endRadius].allSatisfy { $0.isFinite && (0...512).contains($0) } && max(startRadius, endRadius) > 0
    }
    func radius(at t: Float) -> Float { startRadius + (endRadius - startRadius) * curve.value(at: t) }
    var description: String {
        geometry.description + "；曲线：" + curve.description + String(format: "；高斯半径 %.3f → %.3f 像素；固定尺度空间插值近似", startRadius, endRadius)
    }
    func variants(scale: Float, maximum: Float) -> [GradientBlurParameters] {
        var values = [GradientBlurParameters]()
        for sign in [Float(-1), Float(1)] {
            var a = self; a.startRadius = min(maximum, max(0, startRadius + sign * max(0.5, startRadius * 0.4) * scale))
            var b = self; b.endRadius = min(maximum, max(0, endRadius + sign * max(0.5, endRadius * 0.4) * scale))
            values += [a, b]
        }
        var geometries = GradientEstimator.nearby(geometry, scale: scale)
        if case let .linear(angle, start, end) = geometry {
            geometries = geometries.filter { if case let .linear(a, _, _) = $0 { return a == angle }; return true }
            for sign in [Float(-1), Float(1)] {
                geometries.append(.linear(angle: min(.pi * 2, max(-.pi * 2, angle + sign * .pi / 12 * scale)), start: start, end: end))
            }
        }
        for geometry in geometries {
            var value = self; value.geometry = geometry; values.append(value)
        }
        if curve.kind == .power {
            for direction in [Float(-1), Float(1)] {
                var value = self
                value.curve.exponent = min(10, max(0.1, curve.exponent + direction * 0.5 * scale))
                values.append(value)
            }
        }
        return values.filter(\.isValid)
    }
}
