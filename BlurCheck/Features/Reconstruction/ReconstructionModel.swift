import SwiftUI

@MainActor
final class ReconstructionModel: ObservableObject {
    @Published private(set) var result: ReconstructionResult?
    @Published private(set) var running = false
    @Published private(set) var error: String?
    private let work = AnalysisWork<ReconstructionResult>()

    func run(original: CGImage, actual: CGImage, layers: [ReconstructionLayer]) async {
        guard !running else { return }
        running = true; error = nil; result = nil
        defer { running = false }
        do {
            result = try await work.run {
                try ReconstructionEngine.reconstruct(original: original, actual: actual, layers: layers)
            }
        } catch is CancellationError { }
        catch { self.error = error.localizedDescription }
    }
    func cancel() { work.cancel() }
    func invalidate() { cancel(); result = nil; error = nil }

}

