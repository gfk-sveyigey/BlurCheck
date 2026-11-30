import Foundation
import CoreGraphics

/// Geometry is local to the effect's rectangle. Radial radius is measured in
/// rectangle-height units so circles remain circular in pixel space.
enum GradientGeometry: Equatable, Sendable {
    case linear(angle: Float, start: Float, end: Float)
    case radial(center: CGPoint, radius: Float)

    var isValid: Bool {
        switch self {
        case let .linear(angle, start, end):
            return angle.isFinite && abs(angle) <= 2 * .pi && start.isFinite && end.isFinite &&
                start >= 0 && end <= 1 && end - start >= 0.001
        case let .radial(center, radius):
            return center.x.isFinite && center.y.isFinite && (0...1).contains(center.x) && (0...1).contains(center.y) &&
                radius.isFinite && (0.02...8).contains(radius)
        }
    }

    func prepared(width: Int, height: Int) -> GradientCoordinate {
        let aspect = Float(width) / Float(max(1, height))
        switch self {
        case let .linear(angle, start, end):
            let dx = cos(angle), dy = sin(angle)
            let low = min(0, dx * aspect) + min(0, dy), high = max(0, dx * aspect) + max(0, dy)
            let range = max(0.000001, high - low), span = max(0.000001, end - start)
            return .linear(x: aspect * dx / range / span, y: dy / range / span, offset: (-low / range - start) / span)
        case let .radial(center, radius):
            return .radial(x: Float(center.x), y: Float(center.y), aspect: aspect, radius: radius)
        }
    }

    func value(x: Float, y: Float, width: Int, height: Int) -> Float {
        prepared(width: width, height: height).value(x: x, y: y)
    }

    var description: String {
        switch self {
        case let .linear(angle, start, end):
            return String(format: "线性渐变，方向 %.1f°，起止位置 %.3f%%…%.3f%%", angle * 180 / .pi, start * 100, end * 100)
        case let .radial(center, radius):
            return String(format: "径向渐变，中心 (%.3f%%, %.3f%%)，半径为区域高度的 %.3f%%", center.x * 100, center.y * 100, radius * 100)
        }
    }
}

struct GradientMaskParameters: Equatable, Sendable {
    var geometry: GradientGeometry
    var startColor: EffectColor
    var endColor: EffectColor
    var startOpacity: Float
    var endOpacity: Float
    var curve = GradientCurve()

    var isValid: Bool {
        geometry.isValid && curve.isValid && [startOpacity, endOpacity].allSatisfy { $0.isFinite && (0...1).contains($0) } &&
            (startColor.components + endColor.components).allSatisfy { $0.isFinite && (0...1).contains($0) }
    }

    /// Premultiplied endpoint interpolation: color and opacity may both vary.
    func composite(source: Float, channel: Int, position: Float) -> Float {
        let t = curve.value(at: position)
        let opacity = (1 - t) * startOpacity + t * endOpacity
        let color = (1 - t) * startOpacity * startColor.component(channel) + t * endOpacity * endColor.component(channel)
        return min(1, max(0, source * (1 - opacity) + color))
    }

    var endpointVariation: Float {
        let premultiplied = zip(startColor.components, endColor.components).map { abs(startOpacity * $0.0 - endOpacity * $0.1) }
        return max(abs(endOpacity - startOpacity), premultiplied.max() ?? 0)
    }
    var description: String {
        let start = startOpacity < 0.01 ? "起点近透明，颜色不可可靠辨识" : "起点" + startColor.description
        let end = endOpacity < 0.01 ? "终点近透明，颜色不可可靠辨识" : "终点" + endColor.description
        return geometry.description + "；曲线：" + curve.description + String(format: "；不透明度 %.3f%% → %.3f%%；", startOpacity * 100, endOpacity * 100) + start + "；" + end
    }
}


/// Cached geometry coefficients avoid trigonometry in full-resolution pixel loops.
enum GradientCoordinate {
    case linear(x: Float, y: Float, offset: Float)
    case radial(x: Float, y: Float, aspect: Float, radius: Float)
    func value(x: Float, y: Float) -> Float {
        switch self {
        case let .linear(ax, ay, offset): return min(1, max(0, ax * x + ay * y + offset))
        case let .radial(cx, cy, aspect, radius):
            let dx = (x - cx) * aspect, dy = y - cy
            return min(1, max(0, sqrt(dx * dx + dy * dy) / radius))
        }
    }
}
