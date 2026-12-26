import Foundation

/// How the FFT is set up for a job. A longer frame separates low notes and gives finer pitch but
/// reacts more slowly, so each use gets its own setting.
nonisolated struct AnalysisTuning: Equatable, Sendable {
    let frameSize: Int
    let hopSize: Int
    /// How many recent readings are combined (median) to steady a display.
    let smoothingFrames: Int

    /// Play Along: quick (about 93 ms window, 12 ms hop) so colors appear almost as the note sounds.
    static let playAlong = AnalysisTuning(frameSize: 4096, hopSize: 512, smoothingFrames: 1)
    /// Tuner and Pitch Meter: a longer window (about 186 ms) for steadier, more exact cents.
    static let tuner = AnalysisTuning(frameSize: 8192, hopSize: 1024, smoothingFrames: 5)
    /// Low piano notes (below about C3) need a still longer window to separate neighbouring notes.
    static let lowPiano = AnalysisTuning(frameSize: 16384, hopSize: 2048, smoothingFrames: 3)

    /// The tuning to use for a lowest expected note on an instrument.
    static func forTuner(lowestSoundingMidi: Int) -> AnalysisTuning {
        lowestSoundingMidi < 48 ? .lowPiano : .tuner
    }
}

nonisolated struct VerifiedPitch: Equatable, Sendable {
    let frequencyHz: Double
    let confidence: Double
    /// False when the time-domain and FFT checks disagreed by an octave and the choice was a judgement call.
    let octaveAgreed: Bool
}

/// Cross-checks the time-domain (YIN) pitch against the spectrum. It refines the frequency to a
/// fraction of a bin by parabolic interpolation, and uses a harmonic product spectrum to catch octave
/// errors: the note reading an octave too high or too low, the most common mistake in pitch detection.
nonisolated enum PitchVerifier {
    /// The frequency of the spectral peak near `frequencyHz`, to a fraction of a bin. Nil if there is no peak.
    static func refinedFrequency(near frequencyHz: Double, in spectrum: Spectrum) -> Double? {
        guard let peak = spectrum.peak(near: frequencyHz, cents: 60), peak.bin > 1, peak.bin + 1 < spectrum.magnitudes.count else { return nil }
        // Interpolate on the log of the magnitudes: a windowed sine's peak is close to a parabola there.
        let before = log(Double(max(spectrum.magnitudes[peak.bin - 1], 1e-9)))
        let centre = log(Double(max(spectrum.magnitudes[peak.bin], 1e-9)))
        let after = log(Double(max(spectrum.magnitudes[peak.bin + 1], 1e-9)))
        let denominator = before - 2 * centre + after
        guard abs(denominator) > 1e-12 else { return spectrum.frequency(ofBin: peak.bin) }
        let offset = max(-0.5, min(0.5, 0.5 * (before - after) / denominator))
        return (Double(peak.bin) + offset) * spectrum.binWidthHz
    }

    /// The fundamental the harmonic product spectrum favours between two limits: each candidate is
    /// scored by multiplying the spectrum at its first few multiples, which only a true fundamental
    /// scores high on.
    static func harmonicProductFrequency(
        in spectrum: Spectrum, minimumHz: Double, maximumHz: Double, harmonics: Int = 4
    ) -> Double? {
        guard spectrum.binWidthHz > 0 else { return nil }
        let lowBin = max(1, Int((minimumHz / spectrum.binWidthHz).rounded(.down)))
        let highBin = min(spectrum.magnitudes.count / harmonics - 1, Int((maximumHz / spectrum.binWidthHz).rounded(.up)))
        guard lowBin < highBin else { return nil }
        // A harmonic that is absent counts as the noise floor, not as zero: a clarinet has almost no
        // even harmonics, and a zero would make every candidate score about the same.
        let floor = Double(max(spectrum.noiseFloor, 1e-9))
        var best: (bin: Int, score: Double)?
        for bin in lowBin...highBin {
            var score = 1.0
            for harmonic in 1...harmonics { score *= max(Double(spectrum.magnitudes[bin * harmonic]), floor) }
            if best == nil || score > best!.score { best = (bin, score) }
        }
        guard let best else { return nil }
        return refinedFrequency(near: spectrum.frequency(ofBin: best.bin), in: spectrum) ?? spectrum.frequency(ofBin: best.bin)
    }

    /// Combines a YIN estimate with the spectrum. Within a semitone the two are averaged (the FFT only
    /// when its bins are fine enough to help); an octave disagreement goes to the frequency whose own
    /// fundamental stands out more (the time-domain pitch wins unless the spectrum is clearly stronger), with lower confidence.
    static func verify(_ estimate: PitchEstimate, in spectrum: Spectrum, minimumHz: Double, maximumHz: Double) -> VerifiedPitch {
        guard let hps = harmonicProductFrequency(in: spectrum, minimumHz: minimumHz, maximumHz: maximumHz) else {
            return VerifiedPitch(frequencyHz: estimate.frequencyHz, confidence: estimate.confidence * 0.8, octaveAgreed: true)
        }
        let centsApart = PitchMath.cents(from: estimate.frequencyHz, to: hps)
        if abs(centsApart) < 100 {
            // Bins finer than about 1% of the note let the FFT peak add real precision.
            let canRefine = spectrum.binWidthHz <= estimate.frequencyHz * 0.01
            let refined = canRefine ? refinedFrequency(near: estimate.frequencyHz, in: spectrum) : nil
            if let refined, abs(PitchMath.cents(from: estimate.frequencyHz, to: refined)) < 20 {
                return VerifiedPitch(frequencyHz: (estimate.frequencyHz + refined) / 2, confidence: estimate.confidence, octaveAgreed: true)
            }
            return VerifiedPitch(frequencyHz: estimate.frequencyHz, confidence: estimate.confidence, octaveAgreed: true)
        }
        // Disagreement. An octave apart is the classic case; anything else is distrusted.
        let octaveApart = abs(abs(centsApart) - 1200) < 100
        guard octaveApart else {
            return VerifiedPitch(frequencyHz: estimate.frequencyHz, confidence: estimate.confidence * 0.5, octaveAgreed: false)
        }
        // The right answer has the note's own fundamental standing out of the noise. The harmonic
        // product spectrum alone is fooled by a clarinet's odd-only overtones into reading an octave
        // low, so it only overrules the time-domain pitch when its fundamental is clearly stronger.
        let overruled = spectrum.signalToNoise(near: hps) > spectrum.signalToNoise(near: estimate.frequencyHz) * 1.5
        let chosen = overruled ? hps : estimate.frequencyHz
        // Keeping the time-domain pitch is normal for a clarinet (its missing even harmonics make the
        // spectrum look an octave low), so that costs almost no confidence; overruling it costs more.
        let confidence = estimate.confidence * (overruled ? 0.6 : 0.9)
        return VerifiedPitch(frequencyHz: chosen, confidence: confidence, octaveAgreed: false)
    }
}
