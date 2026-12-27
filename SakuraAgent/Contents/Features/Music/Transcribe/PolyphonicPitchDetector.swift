import Foundation

/// One note heard in one frame, with how strong its fundamental is (used to spot a note struck again).
nonisolated struct DetectedPitch: Equatable, Sendable {
    let midiNumber: Int
    let magnitude: Float
}

/// Finds the notes sounding together in one spectrum, strongest first. It scores every candidate note by
/// the strength of its fundamental and first harmonics, takes the best, removes that note's harmonics from
/// what is left (so an octave or a fifth above is not mistaken for a new note), and repeats.
///
/// Limits, on purpose: a note exactly an octave above another sounding note shares all its harmonics and is
/// not reported separately, and the lowest piano notes (below about A1) are too close together to tell apart.
nonisolated struct PolyphonicPitchDetector: Sendable {
    var lowestMidi = 21
    var highestMidi = 108
    var maximumNotes = 6
    var referenceA4Hz = PitchMath.defaultReferenceA4Hz
    /// A note's fundamental must reach this share of the frame's strongest peak.
    var relativeThreshold: Float = 0.1
    var harmonicsScored = 6
    var harmonicsRemoved = 8

    init() {}

    func detect(in spectrum: Spectrum) -> [DetectedPitch] {
        var residual = spectrum.magnitudes
        guard let strongest = residual.max(), strongest > 0 else { return [] }
        let threshold = max(strongest * relativeThreshold, spectrum.noiseFloor * 4)
        let binWidth = spectrum.binWidthHz
        var found: [DetectedPitch] = []

        while found.count < maximumNotes {
            var best: (midi: Int, score: Float, fundamental: Float)?
            for midi in lowestMidi...highestMidi {
                let frequency = PitchMath.frequency(forMidiNumber: Double(midi), referenceA4Hz: referenceA4Hz)
                guard frequency * 1.05 < spectrum.frequency(ofBin: residual.count - 1) else { break }
                guard let fundamental = Self.peak(in: residual, binWidth: binWidth, near: frequency, cents: 35),
                      fundamental.magnitude >= threshold,
                      Self.isLocalPeak(spectrum.magnitudes, bin: fundamental.bin) else { continue }
                var score = fundamental.magnitude
                for harmonic in 2...harmonicsScored {
                    score += Self.peak(in: residual, binWidth: binWidth, near: frequency * Double(harmonic), cents: 35)?.magnitude ?? 0
                }
                if best == nil || score > best!.score { best = (midi, score, fundamental.magnitude) }
            }
            guard let best else { break }
            found.append(DetectedPitch(midiNumber: best.midi, magnitude: best.fundamental))

            // Clear the note's own peaks (and the Hann window's two-bin skirt around each).
            let frequency = PitchMath.frequency(forMidiNumber: Double(best.midi), referenceA4Hz: referenceA4Hz)
            for harmonic in 1...harmonicsRemoved {
                guard let peak = Self.peak(in: residual, binWidth: binWidth, near: frequency * Double(harmonic), cents: 40) else { continue }
                let low = max(1, peak.bin - 2)
                let high = min(residual.count - 1, peak.bin + 2)
                for bin in low...high { residual[bin] = 0 }
            }
        }
        return found
    }

    /// Whether a bin stands above both neighbours in the original spectrum. The skirt of a loud note
    /// rises towards it, so a bin on the skirt is not a note of its own.
    private static func isLocalPeak(_ magnitudes: [Float], bin: Int) -> Bool {
        guard bin > 0, bin < magnitudes.count - 1 else { return false }
        return magnitudes[bin] >= magnitudes[bin - 1] && magnitudes[bin] >= magnitudes[bin + 1]
    }

    /// The strongest bin within `cents` of `frequencyHz` (at least one bin each side).
    private static func peak(in magnitudes: [Float], binWidth: Double, near frequencyHz: Double, cents: Double) -> (magnitude: Float, bin: Int)? {
        guard frequencyHz > 0, binWidth > 0 else { return nil }
        let ratio = pow(2, cents / 1200)
        let low = max(1, Int(((frequencyHz / ratio) / binWidth).rounded(.down)))
        let high = min(magnitudes.count - 1, Int(((frequencyHz * ratio) / binWidth).rounded(.up)))
        guard low <= high else { return nil }
        var best = (magnitude: Float(0), bin: low)
        for bin in low...high where magnitudes[bin] > best.magnitude { best = (magnitudes[bin], bin) }
        return best
    }
}
