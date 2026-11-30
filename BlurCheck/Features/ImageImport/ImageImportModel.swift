import SwiftUI
import PhotosUI

@MainActor
final class ImageImportModel: ObservableObject {
    enum Slot { case original, processed }
    @Published private(set) var original: ImportedImage?
    @Published private(set) var processed: ImportedImage?
    @Published private(set) var loading = false
    @Published var errorMessage: String?
    private let decoding = AnalysisWork<ImportedImage>()
    private var transfer: Task<Data?, Error>?
    private var cancelled = false

    var validation: PairValidation {
        ImagePairValidator.validate(original: original?.pixelSize, processed: processed?.pixelSize)
    }

    func load(_ item: PhotosPickerItem, into slot: Slot) async {
        guard !loading else { return }
        loading = true; cancelled = false
        errorMessage = nil
        defer { loading = false; transfer = nil }
        do {
            let loadingTask = Task { try await item.loadTransferable(type: Data.self) }
            transfer = loadingTask
            guard let data = try await withTaskCancellationHandler(operation: {
                try await loadingTask.value
            }, onCancel: { loadingTask.cancel() }) else {
                throw ImageDecoder.DecodeError.invalidImage
            }
            try Task.checkCancellation()
            guard !cancelled else { throw CancellationError() }
            let image = try await decoding.run { try ImageDecoder.decode(data) }
            guard !cancelled else { throw CancellationError() }
            switch slot {
            case .original: original = image
            case .processed: processed = image
            }
        } catch is CancellationError {
        } catch {
            if !cancelled { errorMessage = error.localizedDescription }
        }
    }

    func loadFile(_ url: URL, into slot: Slot) async {
        guard !loading else { return }
        loading = true; cancelled = false; errorMessage = nil
        defer { loading = false }
        do {
            let image = try await decoding.run { try FileImageLoader.load(url) }
            guard !cancelled else { throw CancellationError() }
            switch slot {
            case .original: original = image
            case .processed: processed = image
            }
        } catch is CancellationError {
        } catch {
            if !cancelled { errorMessage = error.localizedDescription }
        }
    }

    func cancel() { cancelled = true; transfer?.cancel(); decoding.cancel() }
    func clear() { cancel(); original = nil; processed = nil; errorMessage = nil }

    func swap() {
        guard !loading else { return }
        (original, processed) = (processed, original)
    }
}
