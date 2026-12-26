import Foundation

/// Turns analysis frames into the notes she played. At each onset a piano is checked for the notes
/// the score expects (reliable for chords) and for extra strong notes; a single-line instrument gets
/// the pitch that has settled just after the attack.
nonisolated struct HeardNoteCollector {
    let profile: InstrumentProfile
    var referenceA4Hz = PitchMath.defaultReferenceA4Hz
    var calibrationCents = 0.0
    /// A clarinet's pitch can take a moment after the attack to settle; wait this long for it.
    var pitchSettleSeconds = 0.15
    /// An onset is noticed a little after the note really started (the analysis window has to fill);
    /// this is taken off so the time matches the note. To be tuned on real playing.
    var latencySeconds = 0.04

    private let detector = ExpectedNoteDetector()
    private var pendingOnsetTime: Double?

    init(profile: InstrumentProfile) { self.profile = profile }

    /// `expected` is what the score asks for around now (sounding MIDI notes); only a polyphonic
    /// instrument uses it. Returns the notes heard at this frame, usually none.
    mutating func collect(frame: AnalysisFrame, expected: [Int]) -> [HeardNote] {
        if profile.isPolyphonic {
            guard let onset = frame.onset else { return [] }
            let present = detector.evaluate(expected: expected, in: frame.spectrum, referenceA4Hz: referenceA4Hz, calibrationCents: calibrationCents)
                .filter(\.isPresent).map(\.midi)
            let extras = detector.unexpectedNotes(
                expected: expected, in: frame.spectrum, referenceA4Hz: referenceA4Hz, calibrationCents: calibrationCents, maximumCount: 3
            )
            return (present + extras).map { HeardNote(time: onset.time - latencySeconds, midi: $0, centsOffset: 0) }
        }
        if let onset = frame.onset { pendingOnsetTime = onset.time }
        guard let start = pendingOnsetTime else { return [] }
        if let note = frame.nearestNote {
            pendingOnsetTime = nil
            return [HeardNote(time: start - latencySeconds, midi: note.midiNumber, centsOffset: note.centsOffset)]
        }
        if frame.time - start > pitchSettleSeconds { pendingOnsetTime = nil }
        return []
    }
}
