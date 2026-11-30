import SwiftUI

struct ResidualMapView: View {
    let original: CGImage
    let actual: CGImage
    let result: ReconstructionResult
    @Binding var method: ResidualMethod
    @StateObject private var model = ResidualMapModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("残差计算方式", selection: $method) {
                ForEach(ResidualMethod.allCases) { Text($0.title).tag($0) }
            }.pickerStyle(.menu)
            if let visualization = model.visualization, visualization.method == method {
                ResidualInspectionImage(original: original, actual: actual, result: result, visualization: visualization)
                    .id(method)
            } else if model.running {
                ProgressView("正在计算残差图…").frame(maxWidth: .infinity, minHeight: 160)
            }
            if let error = model.error { Text(error).font(.caption).foregroundStyle(.red) }
            Text(method.explanation).font(.caption).foregroundStyle(.secondary)
            Text("固定 0…1 色标：黑→红→黄→白，不自动放大。仅改变残差显示，不改变重建方案或全图评价指标。")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onAppear { update() }
        .onChange(of: method) { _, _ in update() }
        .onDisappear { model.cancel() }
    }
    private func update() { model.schedule(actual: actual, result: result, method: method) }
}

@MainActor
private final class ResidualMapModel: ObservableObject {
    @Published private(set) var visualization: ResidualVisualization?
    @Published private(set) var running = false
    @Published private(set) var error: String?
    private let work = AnalysisWork<ResidualVisualization>()
    private var scheduled: Task<Void, Never>?
    private var generation: UInt64 = 0

    func schedule(actual: CGImage, result: ReconstructionResult, method: ResidualMethod) {
        generation &+= 1
        let token = generation, previous = scheduled
        previous?.cancel(); work.cancel()
        visualization = nil; error = nil; running = true
        scheduled = Task { [weak self] in
            await previous?.value
            guard !Task.isCancelled, let self, self.generation == token else { return }
            defer { if self.generation == token { self.running = false; self.scheduled = nil } }
            do {
                let value = try await self.work.run { try ResidualMapEngine.generate(actual: actual, result: result, method: method) }
                guard !Task.isCancelled, self.generation == token else { return }
                self.visualization = value
            } catch is CancellationError { }
            catch { if self.generation == token { self.error = error.localizedDescription } }
        }
    }
    func cancel() { generation &+= 1; scheduled?.cancel(); work.cancel(); running = false }
}
