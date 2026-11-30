import Foundation

/// Conservative allocation estimate, not a measured peak or an OS memory guarantee.
/// Full resolution is retained; excessive work is rejected rather than resized.
struct AnalysisMemoryBudget: Sendable {
    let limitBytes: UInt64
    static var device: AnalysisMemoryBudget {
        AnalysisMemoryBudget(limitBytes: min(768 * 1024 * 1024, ProcessInfo.processInfo.physicalMemory / 4))
    }

    func validate(width: Int, height: Int, bytesPerPixel: UInt64 = 80) throws {
        guard width > 0, height > 0, bytesPerPixel > 0 else { throw DifferenceError.invalidRaster }
        let (pixels, pixelOverflow) = UInt64(width).multipliedReportingOverflow(by: UInt64(height))
        let (estimate, byteOverflow) = pixels.multipliedReportingOverflow(by: bytesPerPixel)
        guard !pixelOverflow, !byteOverflow else { throw DifferenceError.invalidRaster }
        guard estimate <= limitBytes else { throw AnalysisResourceError.memoryBudget(estimatedBytes: estimate, budgetBytes: limitBytes) }
    }
}

enum AnalysisResourceError: LocalizedError {
    case memoryBudget(estimatedBytes: UInt64, budgetBytes: UInt64)
    var errorDescription: String? {
        switch self {
        case let .memoryBudget(estimate, budget):
            return "全分辨率任务的缓冲区估算约 \(estimate / 1_048_576) 兆字节，超过当前预算 \(budget / 1_048_576) 兆字节。已停止，未自动缩小图片。请使用较小的输入图片。"
        }
    }
}
