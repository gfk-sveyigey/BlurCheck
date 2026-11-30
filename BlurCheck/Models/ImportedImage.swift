import Foundation
import CoreGraphics

struct PixelSize: Equatable, Sendable, CustomStringConvertible {
    let width: Int
    let height: Int
    var description: String { "\(width) × \(height) px" }
}

/// The source bytes stay intact; normalized pixels are a separate representation.
struct ImportedImage: Identifiable, Sendable {
    let id = UUID()
    let originalData: Data
    let encodedSize: PixelSize
    let pixelSize: PixelSize
    let exifOrientation: UInt32
    let sourceColorSpace: String
    let hasAlpha: Bool
    let normalizedImage: CGImage
}
