import Photos
import UIKit

enum ReconstructionPhotoSaver {
    static func save(_ image: CGImage) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw PhotoSaveError.denied }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAsset(from: UIImage(cgImage: image))
        }
    }
}

private enum PhotoSaveError: LocalizedError {
    case denied
    var errorDescription: String? {
        "未获得添加照片权限。请在系统设置中允许 BlurCheck 添加照片后重试。"
    }
}
