import SwiftUI
import PhotosUI

@MainActor
final class ImageImportModel: ObservableObject {
    enum Slot { case original, processed }
    @Published private(set) var original: ImportedImage?
    @Published private(set) var processed: ImportedImage?
    @Published private(set) var loading = false
    @Published var errorMessage: String?

    var validation: PairValidation {
        ImagePairValidator.validate(original: original?.pixelSize, processed: processed?.pixelSize)
    }

    func load(_ item: PhotosPickerItem, into slot: Slot) async {
        guard !loading else { return }
        loading = true
        errorMessage = nil
        defer { loading = false }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                throw ImageDecoder.DecodeError.invalidImage
            }
            let image = try await Task.detached(priority: .userInitiated) {
                try ImageDecoder.decode(data)
            }.value
            switch slot {
            case .original: original = image
            case .processed: processed = image
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func swap() {
        guard !loading else { return }
        (original, processed) = (processed, original)
    }
}
