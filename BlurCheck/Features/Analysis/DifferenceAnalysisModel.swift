import SwiftUI

@MainActor
final class DifferenceAnalysisModel: ObservableObject {
    @Published private(set) var result: DifferenceResult?
    @Published private(set) var isRunning = false
    @Published private(set) var effectResults: [RegionEffectAnalysis] = []
    @Published private(set) var error: String?
    private let work = AnalysisWork<DifferenceResult>()
    private let effectWork = AnalysisWork<[RegionEffectAnalysis]>()

    func analyze(original: ImportedImage, processed: ImportedImage, selections: [ManualSelection]) async {
        guard !isRunning else { return }
        result = nil; effectResults = []; error = nil; isRunning = true
        let originalImage = original.normalizedImage, processedImage = processed.normalizedImage
        defer { isRunning = false }
        do {
            result = try await work.run {
                try DifferenceEngine.analyze(original: originalImage, processed: processedImage, selections: selections)
            }
        }
        catch is CancellationError { }
        catch { self.error = error.localizedDescription }
    }

    func analyzeEffects(original: ImportedImage, processed: ImportedImage, selections: [ManualSelection]) async {
        guard !isRunning else { return }
        guard selections.allSatisfy(\.isValid) else { error = DifferenceError.invalidSelection.localizedDescription; return }
        let regions: [EffectRegion]
        if selections.isEmpty {
            regions = result?.regions.map { EffectRegion(id: $0.id, bounds: $0.pixelBounds) } ?? []
        } else {
            let width = CGFloat(original.pixelSize.width), height = CGFloat(original.pixelSize.height)
            regions = selections.map { selection in
                let xs = selection.vertices.map(\.x), ys = selection.vertices.map(\.y)
                let bounds = CGRect(x: xs.min()! * width, y: ys.min()! * height,
                    width: (xs.max()! - xs.min()!) * width, height: (ys.max()! - ys.min()!) * height)
                return EffectRegion(id: selection.id, bounds: bounds, selection: selection)
            }
        }
        guard !regions.isEmpty else { error = "请先检测变化区域，或绘制手动选区。"; return }
        isRunning = true; error = nil; effectResults = []
        let originalImage = original.normalizedImage, processedImage = processed.normalizedImage
        defer { isRunning = false }
        do {
            effectResults = try await effectWork.run {
                try ReverseEngine().analyze(original: originalImage, processed: processedImage, regions: regions)
            }
        } catch is CancellationError { }
        catch { self.error = error.localizedDescription }
    }

    func cancel() { work.cancel(); effectWork.cancel() }

    func invalidate() {
        cancel(); result = nil; effectResults = []; error = nil
    }
}
