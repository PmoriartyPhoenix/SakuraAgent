import Foundation

nonisolated enum TunerState: Equatable, Sendable {
    case inTune
    case sharp
    case flat
}

/// What the tuner shows for one measured pitch.
nonisolated struct TunerReading: Equatable, Sendable {
    /// The note being tuned to (sounding pitch).
    let soundingMidi: Int
    let soundingName: String
    /// The written note for a transposing instrument (a B♭ clarinet), nil when it matches the sounding one.
    let writtenName: String?
    /// How far from that note, in cents: negative is flat, positive is sharp.
    let centsOffset: Double
    let state: TunerState
    let frequencyHz: Double
}

/// The two usual ways to tune a B♭ clarinet.
nonisolated enum ClarinetTuningTarget: String, CaseIterable, Equatable, Sendable {
    /// Band: tune to a concert B♭ (written C).
    case concertBFlat
    /// Orchestra: tune to a concert A (written B).
    case concertA

    var soundingMidi: Int {
        switch self {
        case .concertBFlat: return 70
        case .concertA: return 69
        }
    }

    var displayName: String {
        switch self {
        case .concertBFlat: return appString("Concert B♭ (band)")
        case .concertA: return appString("Concert A (orchestra)")
        }
    }
}

/// Turns a measured frequency into a tuner reading. Pure and testable: the A4 reference, the
/// instrument's calibration offset and an optional target note are the only inputs besides the sound.
nonisolated struct TunerModel: Equatable, Sendable {
    /// Cents either side of a note that count as in tune.
    static let inTuneZoneCents = 5.0
    /// A4 can be moved between these (440 Hz is standard; many orchestras use 442).
    static let allowedReferenceRange = 430.0...450.0

    var referenceA4Hz = PitchMath.defaultReferenceA4Hz {
        didSet { referenceA4Hz = min(max(referenceA4Hz, Self.allowedReferenceRange.lowerBound), Self.allowedReferenceRange.upperBound) }
    }
    /// How many cents sharp (+) or flat (-) the instrument is known to sit.
    var calibrationCents = 0.0
    var transposition = InstrumentTransposition.concertPitch
    /// When set, the reading is measured against this sounding note (for example the clarinet's tuning note).
    var targetSoundingMidi: Int?

    init() {}

    func reading(frequencyHz: Double) -> TunerReading? {
        guard frequencyHz > 0 else { return nil }
        let fractional = PitchMath.fractionalMidiNumber(forFrequency: frequencyHz, referenceA4Hz: referenceA4Hz) - calibrationCents / 100
        let midi: Int
        // A target only applies when the player is within a semitone of it; farther off, show the note actually heard.
        if let target = targetSoundingMidi, abs(fractional - Double(target)) <= 1 {
            midi = target
        } else {
            midi = Int(fractional.rounded())
        }
        let cents = (fractional - Double(midi)) * 100
        let state: TunerState = abs(cents) <= Self.inTuneZoneCents ? .inTune : (cents > 0 ? .sharp : .flat)
        let written = transposition.semitonesSoundingBelowWritten == 0
            ? nil : MusicNoteName.name(midi: transposition.writtenMidiNumber(fromSounding: midi))
        return TunerReading(
            soundingMidi: midi, soundingName: MusicNoteName.name(midi: midi), writtenName: written,
            centsOffset: cents, state: state, frequencyHz: frequencyHz
        )
    }

    /// Advice for a clarinet player, or nil for other instruments.
    static func advice(for reading: TunerReading, instrument: InstrumentProfile.Kind) -> String? {
        guard instrument == .bFlatClarinet else { return nil }
        switch reading.state {
        case .inTune: return appString("In tune. Remember that the pitch rises as the clarinet warms up.")
        case .sharp: return appString("Sharp: pull the barrel out a little.")
        case .flat: return appString("Flat: push the barrel in a little, or warm the clarinet with your breath first.")
        }
    }
}
