import Foundation

/// Copies provider data while access is valid; keeps no bookmark or cached file.
enum FileImageLoader {
    static func load(_ url: URL) throws -> ImportedImage {
        guard url.isFileURL else { throw ImageDecoder.DecodeError.invalidImage }
        try Task.checkCancellation()
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        var coordinationError: NSError?
        var decoded: Result<ImportedImage, Error>?
        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(readingItemAt: url, options: [], error: &coordinationError) { readableURL in
            decoded = Result {
                try Task.checkCancellation()
                let data = try Data(contentsOf: readableURL)
                return try ImageDecoder.decode(data)
            }
        }
        try Task.checkCancellation()
        if let coordinationError { throw coordinationError }
        guard let decoded else { throw ImageDecoder.DecodeError.invalidImage }
        return try decoded.get()
    }
}
