import SwiftUI

@MainActor
final class ReconstructionModel: ObservableObject {
    @Published private(set) var result: ReconstructionResult?
    @Published private(set) var running = false
    @Published private(set) var error: String?
    private let work = AnalysisWork<ReconstructionResult>()
    private var scheduled: Task<Void, Never>?
    private var generation: UInt64 = 0

    /// Replace the pending plan, drain its worker, then debounce before allocating
    /// full-resolution buffers. Only the latest generation can publish state.
    func schedule(original: CGImage, actual: CGImage, layers: [ReconstructionLayer]) {
        generation &+= 1
        let token = generation
        let previous = scheduled
        previous?.cancel()
        work.cancel()
        result = nil; error = nil; running = true
        scheduled = Task { [weak self] in
            await previous?.value
            guard !Task.isCancelled else { return }
            do { try await Task.sleep(for: .milliseconds(300)) }
            catch { return }
            guard let self, self.generation == token, !Task.isCancelled else { return }
            defer {
                if self.generation == token { self.running = false; self.scheduled = nil }
            }
            do {
                let value = try await self.work.run {
                    try ReconstructionEngine.reconstruct(original: original, actual: actual, layers: layers)
                }
                guard self.generation == token, !Task.isCancelled else { return }
                self.result = value
            } catch is CancellationError { }
            catch {
                if self.generation == token, !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }

    func cancel() {
        generation &+= 1
        scheduled?.cancel()
        // Keep the task handle until replacement: the next plan must await drain.
        work.cancel()
        running = false
    }
    func invalidate() { cancel(); result = nil; error = nil }
}
