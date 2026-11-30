import Foundation
import CoreGraphics
import Accelerate

struct AnalysisRaster: Sendable {
    let width: Int
    let height: Int
    let rgba: [UInt8] // Premultiplied sRGB, RGBA, top-left origin.

    init(width: Int, height: Int, rgba: [UInt8]) throws {
        guard width > 0, height > 0, width <= 4096, height <= 4096,
              rgba.count == width * height * 4 else { throw DifferenceError.invalidRaster }
        self.width = width
        self.height = height
        self.rgba = rgba
    }

    init(image: CGImage, maximumDimension: Int = 1024) throws {
        guard (32...2048).contains(maximumDimension), let space = CGColorSpace(name: CGColorSpace.sRGB) else {
            throw DifferenceError.invalidRaster
        }
        let ratio = min(1, Double(maximumDimension) / Double(max(image.width, image.height)))
        let width = max(1, Int((Double(image.width) * ratio).rounded()))
        let height = max(1, Int((Double(image.height) * ratio).rounded()))
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let success = bytes.withUnsafeMutableBytes { storage -> Bool in
            guard let context = CGContext(data: storage.baseAddress, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard success else { throw DifferenceError.invalidRaster }
        try self.init(width: width, height: height, rgba: bytes)
    }

    func reduced() throws -> AnalysisRaster {
        let w = max(1, (width + 1) / 2), h = max(1, (height + 1) / 2)
        var output = [UInt8](repeating: 0, count: w * h * 4)
        let status = rgba.withUnsafeBytes { source in
            output.withUnsafeMutableBytes { destination in
                var input = vImage_Buffer(data: UnsafeMutableRawPointer(mutating: source.baseAddress!),
                    height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: width * 4)
                var result = vImage_Buffer(data: destination.baseAddress!, height: vImagePixelCount(h),
                    width: vImagePixelCount(w), rowBytes: w * 4)
                return vImageScale_ARGB8888(&input, &result, nil, vImage_Flags(kvImageHighQualityResampling))
            }
        }
        guard status == kvImageNoError else { throw DifferenceError.invalidRaster }
        return try AnalysisRaster(width: w, height: h, rgba: output)
    }

    var luminance: [Float] {
        (0..<(width * height)).map { i in
            let offset = i * 4
            return (0.2126 * Float(rgba[offset]) + 0.7152 * Float(rgba[offset + 1]) + 0.0722 * Float(rgba[offset + 2])) / 255
        }
    }
}

enum DifferenceError: LocalizedError {
    case sizeMismatch, invalidRaster, invalidSelection, tooManyRegions
    var errorDescription: String? {
        switch self {
        case .sizeMismatch: return "两张图片的像素尺寸必须完全一致，不能通过缩放绕过检查。"
        case .invalidRaster: return "无法创建分析图像，或分析配置超出支持范围。"
        case .tooManyRegions: return "变化区域过于碎片化（超过 1024 个），请缩小手动分析范围。"
        case .invalidSelection: return "选区无效，请绘制至少三个顶点且有面积的多边形。"
        }
    }
}
