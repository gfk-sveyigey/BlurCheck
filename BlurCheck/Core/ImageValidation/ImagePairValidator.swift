import Foundation

enum PairValidation: Equatable {
    case missingImages
    case sizeMismatch(original: PixelSize, processed: PixelSize)
    case valid

    var message: String {
        switch self {
        case .missingImages: return "请选择 Original 和 Processed 两张图片。"
        case let .sizeMismatch(original, processed):
            return "图片尺寸不匹配：Original 为 \(original)，Processed 为 \(processed)。请重新选择图片；不会自动缩放。"
        case .valid: return "像素尺寸一致，可以开始对比。"
        }
    }
}

enum ImagePairValidator {
    static func validate(original: PixelSize?, processed: PixelSize?) -> PairValidation {
        guard let original, let processed else { return .missingImages }
        return original == processed ? .valid : .sizeMismatch(original: original, processed: processed)
    }
}
