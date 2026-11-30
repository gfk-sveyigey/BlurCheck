import Foundation
import ImageIO
import CoreImage

/// Runs off the main actor. Full-resolution images are never resized to satisfy validation.
enum ImageDecoder {
    enum DecodeError: LocalizedError {
        case invalidImage, unsupportedSize, renderFailed
        var errorDescription: String? {
            switch self {
            case .invalidImage: return "无法解码此图片，请选择有效的静态图片。"
            case .unsupportedSize: return "图片过大。第一阶段支持最多 2400 万像素，请选择较小图片。"
            case .renderFailed: return "无法转换图片的方向或色彩空间。"
            }
        }
    }

    static func decode(_ data: Data) throws -> ImportedImage {
        try Task.checkCancellation()
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) == 1,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else { throw DecodeError.invalidImage }
        guard width <= 24_000_000 / height else { throw DecodeError.unsupportedSize }
        try AnalysisMemoryBudget.device.validate(width: width, height: height, bytesPerPixel: 16)
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.uint32Value ?? 1
        guard (1...8).contains(orientation),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let sRGB = CGColorSpace(name: CGColorSpace.sRGB) else { throw DecodeError.invalidImage }
        try Task.checkCancellation()
        let input = CIImage(cgImage: cgImage).oriented(forExifOrientation: Int32(orientation))
        let context = CIContext(options: [.workingColorSpace: sRGB, .cacheIntermediates: false])
        guard let normalized = context.createCGImage(input, from: input.extent, format: .RGBA8, colorSpace: sRGB) else {
            throw DecodeError.renderFailed
        }
        try Task.checkCancellation()
        let alpha = cgImage.alphaInfo
        return ImportedImage(
            originalData: data,
            encodedSize: PixelSize(width: width, height: height),
            pixelSize: PixelSize(width: normalized.width, height: normalized.height),
            exifOrientation: orientation,
            sourceColorSpace: (cgImage.colorSpace?.name as String?) ?? "Unknown",
            hasAlpha: alpha == .first || alpha == .last || alpha == .premultipliedFirst || alpha == .premultipliedLast || alpha == .alphaOnly,
            normalizedImage: normalized
        )
    }
}
