import Foundation
import Accelerate

/// One frame's magnitude spectrum, with helpers to look at specific notes.
nonisolated struct Spectrum: Sendable {
    /// Magnitudes for bins 1...(frameSize/2 - 1); index 0 is bin 0 (unused, set to 0).
    let magnitudes: [Float]
    let binWidthHz: Double
    /// The level peaks are compared with: the typical (median) magnitude, but never less than 0.2%
    /// of the strongest peak (60 dB down), so the leakage around a loud note in very clean sound
    /// is not mistaken for other notes. Worked out once, since every lookup uses it.
    let noiseFloor: Float

    init(magnitudes: [Float], binWidthHz: Double) {
        self.magnitudes = magnitudes
        self.binWidthHz = binWidthHz
        let sorted = magnitudes.dropFirst().sorted()
        let median = sorted.isEmpty ? 0 : sorted[sorted.count / 2]
        noiseFloor = max(median, (sorted.last ?? 0) * 0.002, 1e-9)
    }

    func frequency(ofBin bin: Int) -> Double { Double(bin) * binWidthHz }

    /// The strongest magnitude within `cents` of `frequencyHz` (at least one bin each side), and its bin.
    func peak(near frequencyHz: Double, cents: Double = 30) -> (magnitude: Float, bin: Int)? {
        guard frequencyHz > 0, binWidthHz > 0 else { return nil }
        let ratio = pow(2, cents / 1200)
        let low = max(1, Int(((frequencyHz / ratio) / binWidthHz).rounded(.down)))
        let high = min(magnitudes.count - 1, Int(((frequencyHz * ratio) / binWidthHz).rounded(.up)))
        guard low <= high else { return nil }
        var best = (magnitude: Float(0), bin: low)
        for bin in low...high where magnitudes[bin] > best.magnitude { best = (magnitudes[bin], bin) }
        return best
    }

    /// How many times stronger than the noise floor the spectrum is near `frequencyHz`.
    func signalToNoise(near frequencyHz: Double, cents: Double = 30) -> Float {
        guard let peak = peak(near: frequencyHz, cents: cents) else { return 0 }
        return peak.magnitude / noiseFloor
    }

    /// Odd harmonics (1, 3, 5) against even ones (2, 4, 6) above a fundamental. A clarinet's low
    /// register is strongly odd; a piano is not.
    func oddToEvenRatio(fundamentalHz: Double) -> Float {
        var odd: Float = 0
        var even: Float = 0
        for harmonic in 1...6 {
            let magnitude = peak(near: fundamentalHz * Double(harmonic), cents: 40)?.magnitude ?? 0
            if harmonic.isMultiple(of: 2) { even += magnitude } else { odd += magnitude }
        }
        return odd / max(even, 1e-9)
    }
}

/// A Hann-windowed real FFT (vDSP) for fixed-size frames.
nonisolated struct SpectrumAnalyzer {
    let frameSize: Int
    let sampleRate: Double
    private let fft: vDSP.FFT<DSPSplitComplex>
    private let window: [Float]

    /// `frameSize` must be a power of two (4096 by default: about 10.8 Hz per bin at 44.1 kHz).
    init?(frameSize: Int = 4096, sampleRate: Double) {
        guard frameSize >= 64, frameSize & (frameSize - 1) == 0, sampleRate > 0,
              let fft = vDSP.FFT(log2n: vDSP_Length(frameSize.trailingZeroBitCount), radix: .radix2, ofType: DSPSplitComplex.self)
        else { return nil }
        self.frameSize = frameSize
        self.sampleRate = sampleRate
        self.fft = fft
        self.window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: frameSize, isHalfWindow: false)
    }

    /// The spectrum of the last `frameSize` samples (shorter input is padded with silence at the front).
    func analyze(samples: [Float]) -> Spectrum {
        var frame = [Float](repeating: 0, count: frameSize)
        let used = min(samples.count, frameSize)
        frame.replaceSubrange((frameSize - used)..<frameSize, with: samples.suffix(used))
        vDSP.multiply(frame, window, result: &frame)

        let half = frameSize / 2
        var real = [Float](repeating: 0, count: half)
        var imaginary = [Float](repeating: 0, count: half)
        var magnitudes = [Float](repeating: 0, count: half)
        real.withUnsafeMutableBufferPointer { realBuffer in
            imaginary.withUnsafeMutableBufferPointer { imaginaryBuffer in
                var split = DSPSplitComplex(realp: realBuffer.baseAddress!, imagp: imaginaryBuffer.baseAddress!)
                // Pack the real signal as interleaved even/odd pairs, the layout the real FFT expects.
                frame.withUnsafeBufferPointer { frameBuffer in
                    frameBuffer.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: half) { complexPairs in
                        vDSP_ctoz(complexPairs, 2, &split, 1, vDSP_Length(half))
                    }
                }
                fft.forward(input: split, output: &split)
                vDSP.squareMagnitudes(split, result: &magnitudes)
            }
        }
        // Square roots turn power into amplitude; bin 0 holds DC and Nyquist packed together, so drop it.
        var amplitudes = vForce.sqrt(magnitudes)
        amplitudes[0] = 0
        return Spectrum(magnitudes: amplitudes, binWidthHz: sampleRate / Double(frameSize))
    }
}
