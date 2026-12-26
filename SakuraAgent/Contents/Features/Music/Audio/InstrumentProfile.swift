import Foundation

/// Everything that differs between instruments, kept as data so analysis and grading never
/// scatter "if clarinet" checks around.
nonisolated struct InstrumentProfile: Equatable, Sendable, Identifiable {
    enum Kind: String, CaseIterable, Sendable {
        case piano
        case bFlatClarinet
        case generic
    }

    let kind: Kind
    let displayName: String
    let transposition: InstrumentTransposition
    /// Lowest and highest *sounding* MIDI notes the instrument can play.
    let lowestSoundingMidi: Int
    let highestSoundingMidi: Int
    /// Piano plays chords; a clarinet plays one note at a time.
    let isPolyphonic: Bool
    /// How far from the written note (cents) still counts as right in Play Along.
    let pitchToleranceCents: Double
    /// How far from the written time (seconds) still counts as on time in Play Along.
    let timingToleranceSeconds: Double
    /// A clarinet's soft, legato attacks have no sharp transient, so its onsets come from pitch changes.
    let usesPitchChangeOnsets: Bool

    var id: Kind { kind }

    static let piano = InstrumentProfile(
        kind: .piano, displayName: "Piano", transposition: .concertPitch,
        lowestSoundingMidi: 21, highestSoundingMidi: 108, isPolyphonic: true,
        pitchToleranceCents: 35, timingToleranceSeconds: 0.10, usesPitchChangeOnsets: false
    )

    /// Written E3 to C7 sounds D3 to B♭6, a major second lower.
    static let bFlatClarinet = InstrumentProfile(
        kind: .bFlatClarinet, displayName: "Clarinet (B♭)", transposition: .bFlatClarinet,
        lowestSoundingMidi: 50, highestSoundingMidi: 94, isPolyphonic: false,
        pitchToleranceCents: 50, timingToleranceSeconds: 0.15, usesPitchChangeOnsets: true
    )

    static let generic = InstrumentProfile(
        kind: .generic, displayName: "Other", transposition: .concertPitch,
        lowestSoundingMidi: 36, highestSoundingMidi: 96, isPolyphonic: false,
        pitchToleranceCents: 50, timingToleranceSeconds: 0.15, usesPitchChangeOnsets: false
    )

    static let all: [InstrumentProfile] = [.piano, .bFlatClarinet, .generic]

    static func profile(for kind: Kind) -> InstrumentProfile {
        all.first { $0.kind == kind } ?? .generic
    }

    func containsSounding(midi: Int) -> Bool {
        (lowestSoundingMidi...highestSoundingMidi).contains(midi)
    }

    /// A pitch tracker limited to this instrument's range, with a little room on each side.
    func pitchTracker(sampleRate: Double, referenceA4Hz: Double = PitchMath.defaultReferenceA4Hz) -> PitchTracker {
        let low = PitchMath.frequency(forMidiNumber: Double(lowestSoundingMidi), referenceA4Hz: referenceA4Hz) * 0.9
        let high = PitchMath.frequency(forMidiNumber: Double(highestSoundingMidi), referenceA4Hz: referenceA4Hz) * 1.1
        return PitchTracker(sampleRate: sampleRate, minimumFrequencyHz: low, maximumFrequencyHz: min(high, sampleRate / 4))
    }
}
