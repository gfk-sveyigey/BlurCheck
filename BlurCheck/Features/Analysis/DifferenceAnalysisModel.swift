import SwiftUI

@MainActor
final class DifferenceAnalysisModel: ObservableObject {
    @Published private(set) var result: DifferenceResult?
    @Published private(set) var isRunning = false
    @Published private(set) var error: String?
    private var work: Task<DifferenceResult, Error>?

    func analyze(original: ImportedImage, processed: ImportedImage, selections: [ManualSelection]) async {
        guard !isRunning else { return }
        result = nil; error = nil; isRunning = true
        let originalImage = original.normalizedImage, processedImage = processed.normalizedImage
        let task = Task.detached(priority: .userInitiated) {
            try DifferenceEngine.analyze(original: originalImage, processed: processedImage, selections: selections)
        }
        work = task
        defer { isRunning = false; work = nil }
        do { result = try await task.value }
        catch is CancellationError { }
        catch { self.error = error.localizedDescription }
    }

    func invalidate() { work?.cancel(); result = nil; error = nil }
}
