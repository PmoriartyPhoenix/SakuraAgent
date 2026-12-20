import Foundation
import Accelerate

/// A detected fundamental frequency and how sure the tracker is (0...1).
nonisolated struct PitchEstimate: Equatable, Sendable {
    let frequencyHz: Double
    let confidence: Double
}

/// Monophonic pitch detection with the YIN algorithm: a difference function
/// over the frame (computed with `vDSP` dot products), a cumulative mean
/// normalisation that suppresses octave errors, an absolute threshold, and
/// parabolic interpolation for sub-sample accuracy. This is the core of the
/// tuner and of single-line Play Along.
nonisolated struct PitchTracker: Sendable {
    let sampleRate: Double
    let minimumFrequencyHz: Double
    let maximumFrequencyHz: Double
    /// YIN's absolute threshold; lower is stricter (0.10–0.20 is typical).
    let yinThreshold: Double
    /// Frames quieter than this RMS level are treated as silence.
    let silenceRMSLevel: Float

    init(
        sampleRate: Double,
        minimumFrequencyHz: Double = 60,
        maximumFrequencyHz: Double = 2100,
        yinThreshold: Double = 0.15,
        silenceRMSLevel: Float = 0.005
    ) {
        self.sampleRate = sampleRate
        self.minimumFrequencyHz = minimumFrequencyHz
        self.maximumFrequencyHz = maximumFrequencyHz
        self.yinThreshold = yinThreshold
        self.silenceRMSLevel = silenceRMSLevel
    }

    /// Estimates the pitch of one frame of mono samples, or `nil` for silence,
    /// noise, or a frame too short for the lowest frequency.
    func estimate(samples: [Float]) -> PitchEstimate? {
        guard sampleRate > 0, minimumFrequencyHz > 0, maximumFrequencyHz > minimumFrequencyHz else { return nil }

        let minimumLag = max(2, Int(sampleRate / maximumFrequencyHz))
        let maximumLag = Int(sampleRate / minimumFrequencyHz)
        let integrationWindow = samples.count - maximumLag
        // Need a window at least as long as the longest period to compare.
        guard integrationWindow >= maximumLag / 2, minimumLag < maximumLag else { return nil }

        // Silence gate.
        var rms: Float = 0
        vDSP_rmsqv(samples, 1, &rms, vDSP_Length(samples.count))
        guard rms >= silenceRMSLevel else { return nil }

        let differences = differenceFunction(samples: samples, maximumLag: maximumLag, window: integrationWindow)
        let normalized = cumulativeMeanNormalized(differences)

        guard let lag = pickLag(normalized: normalized, minimumLag: minimumLag, maximumLag: maximumLag) else { return nil }
        let refinedLag = parabolicRefinement(of: differences, around: lag)
        guard refinedLag > 0 else { return nil }

        let confidence = max(0, min(1, 1 - normalized[lag]))
        return PitchEstimate(frequencyHz: sampleRate / refinedLag, confidence: confidence)
    }

    // MARK: YIN steps

    /// d(τ) = Σ (x[j] - x[j+τ])², expanded so each lag needs one dot product:
    /// Σx[j]² + Σx[j+τ]² − 2·Σx[j]·x[j+τ].
    private func differenceFunction(samples: [Float], maximumLag: Int, window: Int) -> [Double] {
        var differences = [Double](repeating: 0, count: maximumLag + 1)
        samples.withUnsafeBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            let windowLength = vDSP_Length(window)
            var leadingEnergy: Float = 0
            vDSP_svesq(base, 1, &leadingEnergy, windowLength)
            for lag in 1...maximumLag {
                var laggedEnergy: Float = 0
                vDSP_svesq(base + lag, 1, &laggedEnergy, windowLength)
                var crossProduct: Float = 0
                vDSP_dotpr(base, 1, base + lag, 1, &crossProduct, windowLength)
                differences[lag] = Double(leadingEnergy) + Double(laggedEnergy) - 2 * Double(crossProduct)
            }
        }
        return differences
    }

    /// d'(τ) = d(τ)·τ / Σ_{j≤τ} d(j), with d'(0) = 1.
    private func cumulativeMeanNormalized(_ differences: [Double]) -> [Double] {
        var normalized = [Double](repeating: 1, count: differences.count)
        var runningSum = 0.0
        for lag in 1..<differences.count {
            runningSum += differences[lag]
            normalized[lag] = runningSum > 0 ? differences[lag] * Double(lag) / runningSum : 1
        }
        return normalized
    }

    /// The first dip under the threshold (walked down to its local minimum),
    /// falling back to the global minimum when none is clearly periodic.
    private func pickLag(normalized: [Double], minimumLag: Int, maximumLag: Int) -> Int? {
        var lag = minimumLag
        while lag < maximumLag {
            if normalized[lag] < yinThreshold {
                while lag + 1 < maximumLag, normalized[lag + 1] < normalized[lag] { lag += 1 }
                return lag
            }
            lag += 1
        }
        // No lag crossed the threshold: accept the best one only if it is still fairly periodic.
        guard let best = (minimumLag..<maximumLag).min(by: { normalized[$0] < normalized[$1] }),
              normalized[best] < 0.35 else { return nil }
        return best
    }

    private func parabolicRefinement(of differences: [Double], around lag: Int) -> Double {
        guard lag > 1, lag + 1 < differences.count else { return Double(lag) }
        let before = differences[lag - 1], here = differences[lag], after = differences[lag + 1]
        let denominator = before - 2 * here + after
        guard abs(denominator) > 1e-12 else { return Double(lag) }
        return Double(lag) + 0.5 * (before - after) / denominator
    }
}
