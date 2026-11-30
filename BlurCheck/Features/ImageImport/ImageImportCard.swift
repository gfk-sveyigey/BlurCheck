import SwiftUI

struct ImageImportCard: View {
    let title: String
    let image: ImportedImage?
    let chooseImage: () -> Void

    var body: some View {
        Button(action: chooseImage) {
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(.headline)
                if let image {
                    Image(decorative: image.normalizedImage, scale: 1)
                        .resizable().scaledToFit().frame(maxWidth: .infinity).frame(height: 170)
                    Text(image.pixelSize.description).font(.caption.monospacedDigit())
                    Text(image.hasAlpha ? "含透明通道" : "无透明通道")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "photo.badge.plus").font(.largeTitle)
                        Text("点击选择图片").font(.subheadline)
                        Text("照片或文件").font(.caption).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity).frame(height: 170)
                }
            }
            .padding().frame(maxWidth: .infinity, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            .contentShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title)，\(image == nil ? "选择图片" : "重新选择图片")")
        .accessibilityHint("从照片图库或文件导入")
    }
}
