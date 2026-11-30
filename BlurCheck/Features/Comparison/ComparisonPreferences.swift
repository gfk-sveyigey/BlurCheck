import SwiftUI

/// Session-only viewing preferences shared by all comparison entry points.
@MainActor
final class ComparisonPreferences: ObservableObject {
    @Published var mode = 1
    @Published var fraction = 0.5
    @Published var left = ComparisonSource.original
    @Published var right = ComparisonSource.processed
}

enum ComparisonSource: String, CaseIterable, Identifiable {
    case original, processed, reconstructed, residual
    var id: String { rawValue }
    var title: String {
        switch self {
        case .original: return "原图"
        case .processed: return "实际处理图"
        case .reconstructed: return "重建图"
        case .residual: return "残差图"
        }
    }
}
