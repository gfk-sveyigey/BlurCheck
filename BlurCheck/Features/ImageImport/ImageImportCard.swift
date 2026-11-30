import SwiftUI
import PhotosUI

struct ImageImportCard: View {
    let title: String
    let image: ImportedImage?
    @Binding var selection: PhotosPickerItem?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            if let image {
                Image(decorative: image.normalizedImage, scale: 1)
                    .resizable().scaledToFit().frame(maxWidth: .infinity).frame(height: 170)
                    .accessibilityLabel("\(title) 图片预览")
                Text(image.pixelSize.description).font(.caption.monospacedDigit())
                Text("方向 \(image.exifOrientation) · \(image.hasAlpha ? "含 Alpha" : "无 Alpha")")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                ContentUnavailableView("尚未选择", systemImage: "photo")
                    .frame(height: 170)
            }
            PhotosPicker(selection: $selection, matching: .images, preferredItemEncoding: .current) {
                Label(image == nil ? "选择图片" : "重新选择", systemImage: "photo.on.rectangle")
            }
            .buttonStyle(.bordered)
        }
        .padding().frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
}
