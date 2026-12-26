import Foundation

/// How much of one expected note the microphone is hearing.
nonisolated struct ExpectedNoteEvidence: Equatable, Sendable {
    /// The sounding MIDI note that was expected.
    let midi: Int
    /// 0...1: the share of the note's first harmonics that stand out from the noise.
    let strength: Float
    let isPresent: Bool
}

/// Checks a spectrum for notes the score says should be sounding. Looking for a known note is far
/// more reliable than guessing which notes are playing, which is why Play Along uses it for chords.
nonisolated struct ExpectedNoteDetector {
    /// How many times stronger than the noise floor a harmonic must be to count.
    var presenceSignalToNoise: Float = 8
    var harmonicsToCheck = 4
    /// A note is only an overtone of the note an octave below when that lower note is this many times stronger.
    var octaveShadowRatio: Float = 1.5

    func frequency(ofMidi midi: Int, referenceA4Hz: Double, calibrationCents: Double) -> Double {
        PitchMath.frequency(forMidiNumber: Double(midi) + calibrationCents / 100, referenceA4Hz: referenceA4Hz)
    }

    func evidence(
        for midi: Int, in spectrum: Spectrum, referenceA4Hz: Double = PitchMath.defaultReferenceA4Hz, calibrationCents: Double = 0
    ) -> ExpectedNoteEvidence {
        let fundamental = frequency(ofMidi: midi, referenceA4Hz: referenceA4Hz, calibrationCents: calibrationCents)
        let strongHarmonics = (1...harmonicsToCheck).filter {
            spectrum.signalToNoise(near: fundamental * Double($0)) >= presenceSignalToNoise
        }
        let fundamentalSignal = spectrum.signalToNoise(near: fundamental)
        let fundamentalPresent = fundamentalSignal >= presenceSignalToNoise
        // Low piano notes can have a weak fundamental but clear overtones, so three harmonics also count.
        var present = fundamentalPresent || strongHarmonics.count >= 3
        // A note an octave above a louder one is just that note's second harmonic, not a note of its own.
        if present, fundamentalPresent, spectrum.signalToNoise(near: fundamental / 2) > fundamentalSignal * octaveShadowRatio {
            present = false
        }
        return ExpectedNoteEvidence(midi: midi, strength: Float(strongHarmonics.count) / Float(harmonicsToCheck), isPresent: present)
    }

    func evaluate(
        expected: [Int], in spectrum: Spectrum, referenceA4Hz: Double = PitchMath.defaultReferenceA4Hz, calibrationCents: Double = 0
    ) -> [ExpectedNoteEvidence] {
        expected.map { evidence(for: $0, in: spectrum, referenceA4Hz: referenceA4Hz, calibrationCents: calibrationCents) }
    }

    /// Strong notes in the spectrum that nothing in `expected` explains (for example a wrong note
    /// in a chord), strongest first. Overtones of expected notes, and of the extra notes found, are skipped.
    func unexpectedNotes(
        expected: [Int], in spectrum: Spectrum, referenceA4Hz: Double = PitchMath.defaultReferenceA4Hz,
        calibrationCents: Double = 0, maximumCount: Int = 3
    ) -> [Int] {
        let expectedFrequencies = expected.map { frequency(ofMidi: $0, referenceA4Hz: referenceA4Hz, calibrationCents: calibrationCents) }
        let floor = spectrum.noiseFloor
        let threshold = floor * presenceSignalToNoise * 1.5

        // Local maxima above the threshold, strongest first.
        var peaks: [(bin: Int, magnitude: Float)] = []
        for bin in 2..<(spectrum.magnitudes.count - 1) {
            let magnitude = spectrum.magnitudes[bin]
            if magnitude >= threshold, magnitude > spectrum.magnitudes[bin - 1], magnitude >= spectrum.magnitudes[bin + 1] {
                peaks.append((bin, magnitude))
            }
        }
        peaks.sort { $0.magnitude > $1.magnitude }

        var accepted: [(midi: Int, frequency: Double)] = []
        var processedBins: [Int] = []
        for peak in peaks {
            // A window leaks a little sound a few bins either side of a strong peak; those side bumps
            // are not notes. Peaks are taken strongest first, so anything this close to one is skipped.
            if processedBins.contains(where: { abs($0 - peak.bin) <= 4 }) { continue }
            processedBins.append(peak.bin)
            let frequency = spectrum.frequency(ofBin: peak.bin)
            guard let note = PitchMath.nearestNote(forFrequency: frequency, referenceA4Hz: referenceA4Hz, calibrationCents: calibrationCents)
            else { continue }
            if isHarmonic(frequency, ofAnyOf: expectedFrequencies, maximumMultiple: 8) { continue }
            if isHarmonic(frequency, ofAnyOf: accepted.map(\.frequency), maximumMultiple: 8) { continue }
            if accepted.contains(where: { $0.midi == note.midiNumber }) { continue }
            accepted.append((note.midiNumber, frequency))
            if accepted.count == maximumCount { break }
        }
        return accepted.map(\.midi)
    }

    /// True when `frequency` sits within about 45 cents of a whole-number multiple of one of `fundamentals`.
    private func isHarmonic(_ frequency: Double, ofAnyOf fundamentals: [Double], maximumMultiple: Int) -> Bool {
        fundamentals.contains { fundamental in
            guard fundamental > 0 else { return false }
            let ratio = frequency / fundamental
            let nearest = ratio.rounded()
            guard nearest >= 1, nearest <= Double(maximumMultiple) else { return false }
            return abs(PitchMath.cents(from: fundamental * nearest, to: frequency)) < 45
        }
    }
}
