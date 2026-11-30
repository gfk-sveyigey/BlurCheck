import Foundation
import CoreGraphics

struct ResidualProbePoint: Hashable, Sendable {
    let x: Int
    let y: Int
}

struct ResidualProbeSample: Sendable {
    let point: ResidualProbePoint
    let original: [UInt8]
    let actual: [UInt8]
    let reconstructed: [UInt8]
    let displayedValue: Float
    let localDisplayedMean: Float
    let localDisplayedMaximum: Float
    let rgbaMAE: Float
    let rgbMAE: Float
    let rgbMSE: Float
    let localRGBMAE: Float
    let localRGBMSE: Float
    let localRGBAMAE: Float
    let localMaximum: Float
    let localWidth: Int
    let localHeight: Int
    let baselineRGBMAE: Float
    let layers: [String]
}
