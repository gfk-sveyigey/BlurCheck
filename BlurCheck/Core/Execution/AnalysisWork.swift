import Foundation

/// Shared task lifetime, cancellation propagation and stale-result protection.
/// A cancelled worker must drain before a replacement can allocate large buffers.
@MainActor
final class AnalysisWork<Value: Sendable> {
    private var worker: Task<Value, Error>?
    private var generation: UInt64 = 0
    var isActive: Bool { worker != nil }

    func run(_ operation: @escaping @Sendable () throws -> Value) async throws -> Value {
        guard worker == nil else { throw AnalysisExecutionError.busy }
        try Task.checkCancellation()
        generation &+= 1
        let token = generation
        let task = Task.detached(priority: .userInitiated, operation: operation)
        worker = task
        defer { worker = nil }
        let value: Value
        do {
            value = try await withTaskCancellationHandler {
                try await task.value
            } onCancel: {
                task.cancel()
            }
        } catch {
            if generation != token || task.isCancelled { throw CancellationError() }
            throw error
        }
        try Task.checkCancellation()
        guard generation == token, !task.isCancelled else { throw CancellationError() }
        return value
    }

    func cancel() { generation &+= 1; worker?.cancel() }
}

enum AnalysisExecutionError: LocalizedError {
    case busy
    var errorDescription: String? { "上一项分析仍在结束，请稍候再试。" }
}
