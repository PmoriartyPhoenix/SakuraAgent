import Foundation

nonisolated enum PitchMeterState: Equatable, Sendable {
    /// No sound: the meter shows "Play a note".
    case silent
    /// Sound, but too soft to read.
    case tooQuiet
    /// Sound with no steady pitch (a breathy start, or noise): the bar dims instead of jumping.
    case unsteady
    case tracking
}

/// Everything the Pitch Meter draws for one moment.
nonisolated struct PitchMeterDisplay: Equatable, Sendable {
    var state: PitchMeterState
    /// The note being heard, in the instrument's written pitch (so a clarinet player sees what she reads).
    var heardNoteName: String?
    /// The sounding note, shown only for a transposing instrument.
    var soundingNoteName: String?
    /// The note the score asks for right now, nil when there is no score or it is on a rest.
    var expectedNoteName: String?
    /// Cents from the expected note (with a score) or from the nearest note (without); nil when not tracking.
    var cents: Double?
    /// Bar position from -1 (flat end) to +1 (sharp end); 0 is dead on the note.
    var level: Double
    /// What a full bar means in cents: 100 with a score, 50 without.
    var scaleLimitCents: Double
    var isInTune: Bool
    /// With a score: she is closer to a different note than the expected one.
    var isPlayingDifferentNote: Bool

    static let idle = PitchMeterDisplay(
        state: .silent, heardNoteName: nil, soundingNoteName: nil, expectedNoteName: nil, cents: nil,
        level: 0, scaleLimitCents: 50, isInTune: false, isPlayingDifferentNote: false
    )
}

/// Works out the Pitch Meter from the tracker's output. It measures from the *expected note* when a
/// score is open (so a note that is flat shows how flat), and from the *nearest note* otherwise. It
/// smooths with a short median and holds the last reading briefly so the bar does not flicker.
nonisolated struct PitchMeterModel: Sendable {
    static let silenceRMS: Float = 0.005
    static let quietRMS: Float = 0.02
    static let minimumConfidence = 0.6
    /// How long the last reading stays after the sound stops, in updates (about 150 ms at 30 updates a second).
    static let holdUpdates = 5
    static let smoothingCount = 5

    var referenceA4Hz = PitchMath.defaultReferenceA4Hz
    var calibrationCents = 0.0
    var transposition = InstrumentTransposition.concertPitch
    /// The sounding MIDI note the score asks for, nil with no score or on a rest.
    var expectedSoundingMidi: Int?

    private var recentFractionalMidi: [Double] = []
    private var lastDisplay = PitchMeterDisplay.idle
    private var updatesSinceSound = 0

    init() {}

    mutating func reset() {
        recentFractionalMidi.removeAll()
        lastDisplay = .idle
        updatesSinceSound = 0
    }

    mutating func update(estimate: PitchEstimate?, rms: Float) -> PitchMeterDisplay {
        let limit = expectedSoundingMidi == nil ? 50.0 : 100.0
        guard rms >= Self.silenceRMS else {
            updatesSinceSound += 1
            if updatesSinceSound <= Self.holdUpdates, lastDisplay.state == .tracking { return lastDisplay }
            recentFractionalMidi.removeAll()
            var idle = PitchMeterDisplay.idle
            idle.scaleLimitCents = limit
            idle.expectedNoteName = expectedNoteName()
            lastDisplay = idle
            return idle
        }
        updatesSinceSound = 0

        guard let estimate, estimate.confidence >= Self.minimumConfidence, estimate.frequencyHz > 0 else {
            // Keep the last position but dim it; a quiet sound is called out separately.
            var dimmed = lastDisplay
            dimmed.state = rms < Self.quietRMS ? .tooQuiet : .unsteady
            dimmed.scaleLimitCents = limit
            dimmed.expectedNoteName = expectedNoteName()
            lastDisplay = dimmed
            return dimmed
        }

        var fractional = PitchMath.fractionalMidiNumber(forFrequency: estimate.frequencyHz, referenceA4Hz: referenceA4Hz) - calibrationCents / 100
        // A jump of most of a semitone is a new note: start the smoothing over rather than averaging two notes.
        if let median = Self.median(recentFractionalMidi), abs(fractional - median) > 0.7 { recentFractionalMidi.removeAll() }
        recentFractionalMidi.append(fractional)
        if recentFractionalMidi.count > Self.smoothingCount { recentFractionalMidi.removeFirst() }
        fractional = Self.median(recentFractionalMidi) ?? fractional

        let nearest = Int(fractional.rounded())
        let reference = expectedSoundingMidi ?? nearest
        let cents = (fractional - Double(reference)) * 100
        let different = expectedSoundingMidi != nil && abs(cents) > 50
        let heardWritten = transposition.writtenMidiNumber(fromSounding: nearest)
        let display = PitchMeterDisplay(
            state: .tracking,
            heardNoteName: MusicNoteName.name(midi: heardWritten),
            soundingNoteName: transposition.semitonesSoundingBelowWritten == 0 ? nil : MusicNoteName.name(midi: nearest),
            expectedNoteName: expectedNoteName(),
            cents: cents,
            level: max(-1, min(1, cents / limit)),
            scaleLimitCents: limit,
            isInTune: !different && abs(cents) <= TunerModel.inTuneZoneCents,
            isPlayingDifferentNote: different
        )
        lastDisplay = display
        return display
    }

    private func expectedNoteName() -> String? {
        expectedSoundingMidi.map { MusicNoteName.name(midi: transposition.writtenMidiNumber(fromSounding: $0)) }
    }

    private static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        return values.sorted()[values.count / 2]
    }

    // MARK: Words for the display

    /// Plain words for how far off she is, also read by VoiceOver: "12 cents sharp".
    static func describe(cents: Double) -> String {
        let rounded = Int(abs(cents).rounded())
        if abs(cents) <= TunerModel.inTuneZoneCents { return appString("In tune") }
        return cents > 0 ? appString("\(rounded) cents sharp") : appString("\(rounded) cents flat")
    }
}

/// The color of one step of the bar, from green near the note through yellow and orange to red.
nonisolated enum PitchMeterColorTier: Equatable, Sendable {
    case onNote
    case close
    case off
    case far

    /// `fraction` is how far along the scale (0 on the note, 1 at the end).
    static func tier(forFraction fraction: Double) -> PitchMeterColorTier {
        switch abs(fraction) {
        case ..<0.1: return .onNote
        case ..<0.4: return .close
        case ..<0.75: return .off
        default: return .far
        }
    }
}
