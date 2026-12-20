import Foundation

/// The note nearest to a measured frequency and how far off it is.
nonisolated struct NoteReading: Equatable, Sendable {
    /// MIDI number of the nearest note (this is the *sounding* pitch).
    let midiNumber: Int
    /// Distance from that note in cents: negative is flat, positive is sharp,
    /// always within -50...50.
    let centsOffset: Double
    /// The frequency that was measured, before any calibration.
    let frequencyHz: Double
}

/// Frequency / MIDI / cents conversions shared by the tuner and Play Along.
nonisolated enum PitchMath {
    static let defaultReferenceA4Hz = 440.0
    static let a4MidiNumber = 69.0

    /// Fractional MIDI number for a frequency (69.0 is A4 at the reference pitch).
    static func fractionalMidiNumber(forFrequency frequencyHz: Double, referenceA4Hz: Double = defaultReferenceA4Hz) -> Double {
        a4MidiNumber + 12 * log2(frequencyHz / referenceA4Hz)
    }

    /// Frequency of a MIDI note at the given A4 reference.
    static func frequency(forMidiNumber midiNumber: Double, referenceA4Hz: Double = defaultReferenceA4Hz) -> Double {
        referenceA4Hz * pow(2, (midiNumber - a4MidiNumber) / 12)
    }

    /// The nearest note and cents offset for a frequency.
    /// - Parameter calibrationCents: how many cents sharp (+) or flat (-) the
    ///   instrument is known to sit (for example a piano that is 20 cents
    ///   flat); it is removed so correct notes do not look wrong.
    static func nearestNote(
        forFrequency frequencyHz: Double,
        referenceA4Hz: Double = defaultReferenceA4Hz,
        calibrationCents: Double = 0
    ) -> NoteReading? {
        guard frequencyHz > 0, referenceA4Hz > 0 else { return nil }
        let fractional = fractionalMidiNumber(forFrequency: frequencyHz, referenceA4Hz: referenceA4Hz) - calibrationCents / 100
        let nearest = fractional.rounded()
        return NoteReading(
            midiNumber: Int(nearest),
            centsOffset: (fractional - nearest) * 100,
            frequencyHz: frequencyHz
        )
    }

    /// Cents between two frequencies (positive when `measured` is higher).
    static func cents(from reference: Double, to measured: Double) -> Double {
        1200 * log2(measured / reference)
    }
}

/// Written-versus-sounding pitch for transposing instruments. The B♭ clarinet
/// sounds a major second (2 semitones) *below* what is written, so what the
/// microphone hears must be shifted up 2 semitones to compare it with the
/// written score, and shifted back down for playback.
nonisolated struct InstrumentTransposition: Equatable, Sendable {
    /// How many semitones lower the instrument sounds than it is written.
    let semitonesSoundingBelowWritten: Int

    static let concertPitch = InstrumentTransposition(semitonesSoundingBelowWritten: 0)
    static let bFlatClarinet = InstrumentTransposition(semitonesSoundingBelowWritten: 2)

    func writtenMidiNumber(fromSounding soundingMidiNumber: Int) -> Int {
        soundingMidiNumber + semitonesSoundingBelowWritten
    }

    func soundingMidiNumber(fromWritten writtenMidiNumber: Int) -> Int {
        writtenMidiNumber - semitonesSoundingBelowWritten
    }
}
