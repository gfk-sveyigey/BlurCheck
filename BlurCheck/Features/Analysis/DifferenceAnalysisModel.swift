import SwiftUI

@MainActor
final class DifferenceAnalysisModel: ObservableObject {
    @Published private(set) var result: DifferenceResult?
    @Published private(set) var isRunning = false
    @Published private(set) var effectResults: [RegionEffectAnalysis] = []
    @Published private(set) var error: String?
    private let work = AnalysisWork<DifferenceResult>()
    private let effectWork = AnalysisWork<[RegionEffectAnalysis]>()

    func analyze(original: ImportedImage, processed: ImportedImage, selections: [ManualSelection], smallDifferencePolicy: SmallDifferencePolicy = .ignore) async {
        guard !isRunning else { return }
        result = nil; effectResults = []; error = nil; isRunning = true
        let originalImage = original.normalizedImage, processedImage = processed.normalizedImage
        defer { isRunning = false }
        do {
            result = try await work.run {
                var configuration = DifferenceConfiguration()
                configuration.smallDifferencePolicy = smallDifferencePolicy
                return try DifferenceEngine.analyze(original: originalImage, processed: processedImage, selections: selections, configuration: configuration)
            }
        }
        catch is CancellationError { }
        catch { self.error = error.localizedDescription }
    }

    func analyzeEffects(original: ImportedImage, processed: ImportedImage, selections: [ManualSelection], smallDifferencePolicy: SmallDifferencePolicy = .ignore, enabledEffects: Set<EffectKind> = Set(EffectKind.allCases), enableJointInference: Bool = true) async {
        guard !isRunning else { return }
        guard !enabledEffects.isEmpty else { error = "请至少启用一种待分析效果。"; return }
        guard selections.allSatisfy(\.isValid) else { error = DifferenceError.invalidSelection.localizedDescription; return }
        let automaticRegions = result?.smallDifferencePolicy == smallDifferencePolicy ? (result?.regions.map(\.effectRegion) ?? []) : []
        guard !selections.isEmpty || !automaticRegions.isEmpty else {
            error = result == nil ? "请先定位变化区域，或手动圈选疑似处理范围。" : "未找到足够的变化区域。可以手动圈选疑似处理范围，或检查两张图片是否相同。"
            return
        }
        isRunning = true; error = nil; effectResults = []
        let originalImage = original.normalizedImage, processedImage = processed.normalizedImage
        defer { isRunning = false }
        do {
            effectResults = try await effectWork.run {
                let regions: [EffectRegion]
                if selections.isEmpty {
                    regions = automaticRegions
                } else if selections.allSatisfy({ $0.partitionMode == .whole }) {
                    // Do not threshold or subdivide a manual logical region.
                    let size = PixelSize(width: originalImage.width, height: originalImage.height)
                    regions = selections.map { EffectRegion(id: $0.id, bounds: $0.pixelBounds(in: size), selection: $0) }
                } else {
                    var configuration = DifferenceConfiguration()
                    configuration.smallDifferencePolicy = smallDifferencePolicy
                    let difference = try DifferenceEngine.analyze(original: originalImage, processed: processedImage, selections: selections, configuration: configuration)
                    regions = difference.regions.map(\.effectRegion)
                }
                var configuration = ReverseSearchConfiguration()
                configuration.enabledEffects = enabledEffects
                configuration.joint.enabled = enableJointInference
                configuration.smallDifferencePolicy = smallDifferencePolicy
                return try ReverseEngine(configuration: configuration).analyze(original: originalImage, processed: processedImage, regions: regions)
            }
        } catch is CancellationError { }
        catch { self.error = error.localizedDescription }
    }

    func cancel() { work.cancel(); effectWork.cancel() }

    func invalidate() {
        cancel(); result = nil; effectResults = []; error = nil
    }
}
