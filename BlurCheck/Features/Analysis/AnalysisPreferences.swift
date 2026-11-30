import SwiftUI

/// Session-only policy shared by full-image localization and all manual regions.
@MainActor
final class AnalysisPreferences: ObservableObject {
    @Published var enableJointInference = true
    @Published var enabledEffects = Set(EffectKind.allCases)
    @Published var ignoreSmallDifferences = true
    var smallDifferencePolicy: SmallDifferencePolicy { ignoreSmallDifferences ? .ignore : .include }
}
