import Foundation
import Accelerate

/// True 2D FFT power bands from up to nine 32x32 full-resolution patches.
/// Patches are sampled; the source image is never globally resized.
struct FrequencyDescriptor {
    let bands: [Float]
    let patchCount: Int
}

enum FrequencyFeatures {
    static func bands(gray: [Float], width: Int, height: Int, support: [Bool]) throws -> FrequencyDescriptor {
        let side = 32, logSize: vDSP_Length = 5
        guard let setup = vDSP_create_fftsetup(logSize, FFTRadix(kFFTRadix2)) else { throw DifferenceError.invalidRaster }
        defer { vDSP_destroy_fftsetup(setup) }
        let patchWidth = min(side, width), patchHeight = min(side, height)
        let xs = Array(Set([0, max(0, (width - patchWidth) / 2), max(0, width - patchWidth)])).sorted()
        let ys = Array(Set([0, max(0, (height - patchHeight) / 2), max(0, height - patchHeight)])).sorted()
        var result = [Float](repeating: 0, count: 8)
        var used: Float = 0
        for y0 in ys { for x0 in xs {
            try Task.checkCancellation()
            var mean: Float = 0, count: Float = 0
            for y in 0..<patchHeight { for x in 0..<patchWidth {
                let i = (y + y0) * width + x + x0
                if support[i] { mean += gray[i]; count += 1 }
            } }
            guard count >= Float(patchWidth * patchHeight) * 0.25 else { continue }
            mean /= count
            var real = [Float](repeating: 0, count: side * side), imaginary = real
            for y in 0..<patchHeight { for x in 0..<patchWidth {
                let i = (y + y0) * width + x + x0
                guard support[i] else { continue }
                let wx = 0.5 - 0.5 * cos(2 * Float.pi * (Float(x) + 0.5) / Float(patchWidth))
                let wy = 0.5 - 0.5 * cos(2 * Float.pi * (Float(y) + 0.5) / Float(patchHeight))
                real[y * side + x] = (gray[i] - mean) * wx * wy
            } }
            real.withUnsafeMutableBufferPointer { re in
                imaginary.withUnsafeMutableBufferPointer { im in
                    var split = DSPSplitComplex(realp: re.baseAddress!, imagp: im.baseAddress!)
                    vDSP_fft2d_zip(setup, &split, 1, 0, logSize, logSize, FFTDirection(FFT_FORWARD))
                }
            }
            for y in 0..<side { for x in 0..<side {
                guard x != 0 || y != 0 else { continue }
                let fx = Float(min(x, side - x)), fy = Float(min(y, side - y))
                let radius = sqrt(fx * fx + fy * fy) / (Float(side) / sqrt(2))
                let band = min(7, Int(radius * 8))
                let i = y * side + x
                let power = (real[i] * real[i] + imaginary[i] * imaginary[i]) / (count * count)
                result[band] += power
            } }
            // Each patch contributes summed power per radial band.
            used += 1
        } }
        let divisor = max(1, used)
        return FrequencyDescriptor(bands: result.map { $0 / divisor }, patchCount: Int(used))
    }
}
