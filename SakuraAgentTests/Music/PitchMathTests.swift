import Testing
import Foundation
@testable import SakuraAgent

struct PitchMathTests {
    @Test func concertAIsMidiSixtyNine() {
        let reading = PitchMath.nearestNote(forFrequency: 440)
        #expect(reading?.midiNumber == 69)
        #expect(abs(reading?.centsOffset ?? 99) < 0.001)
    }

    @Test func middleCFrequencyMapsToMidiSixty() {
        let reading = PitchMath.nearestNote(forFrequency: 261.6256)
        #expect(reading?.midiNumber == 60)
        #expect(abs(reading?.centsOffset ?? 99) < 0.01)
    }

    @Test func frequencyAndMidiRoundTrip() {
        for midi in stride(from: 21.0, through: 108.0, by: 1.0) {
            let frequency = PitchMath.frequency(forMidiNumber: midi)
            #expect(abs(PitchMath.fractionalMidiNumber(forFrequency: frequency) - midi) < 1e-9)
        }
    }

    @Test func sharpAndFlatNotesReportSignedCents() {
        let flat = PitchMath.nearestNote(forFrequency: 440 * pow(2, -20.0 / 1200))
        let sharp = PitchMath.nearestNote(forFrequency: 440 * pow(2, 15.0 / 1200))
        #expect(abs((flat?.centsOffset ?? 0) - (-20)) < 0.01)
        #expect(abs((sharp?.centsOffset ?? 0) - 15) < 0.01)
    }

    @Test func offsetIsAlwaysWithinAQuarterTone() {
        for hundredthsOfSemitone in 0..<100 {
            let frequency = 440 * pow(2, Double(hundredthsOfSemitone) / 1200)
            let offset = PitchMath.nearestNote(forFrequency: frequency)?.centsOffset ?? 99
            #expect(abs(offset) <= 50.0001)
        }
    }

    @Test func alternateReferencePitchShiftsTheReading() {
        // 442 Hz is exactly A4 when the group tunes to A=442.
        let reading = PitchMath.nearestNote(forFrequency: 442, referenceA4Hz: 442)
        #expect(reading?.midiNumber == 69)
        #expect(abs(reading?.centsOffset ?? 99) < 0.001)
    }

    @Test func calibrationRemovesAKnownFlatInstrument() {
        // A piano that sits 20 cents flat plays its A at about 434.9 Hz.
        let flatPianoA = 440 * pow(2, -20.0 / 1200)
        let calibrated = PitchMath.nearestNote(forFrequency: flatPianoA, calibrationCents: -20)
        #expect(calibrated?.midiNumber == 69)
        #expect(abs(calibrated?.centsOffset ?? 99) < 0.01)
    }

    @Test func centsBetweenAnOctaveIsTwelveHundred() {
        #expect(abs(PitchMath.cents(from: 220, to: 440) - 1200) < 1e-9)
    }

    @Test func nonPositiveFrequencyGivesNoReading() {
        #expect(PitchMath.nearestNote(forFrequency: 0) == nil)
        #expect(PitchMath.nearestNote(forFrequency: -5) == nil)
        #expect(PitchMath.nearestNote(forFrequency: 440, referenceA4Hz: 0) == nil)
    }

    @Test func bFlatClarinetSoundsAMajorSecondBelowWritten() {
        let clarinet = InstrumentTransposition.bFlatClarinet
        // Written C5 (72) sounds B♭4 (70).
        #expect(clarinet.soundingMidiNumber(fromWritten: 72) == 70)
        // Hearing B♭4 means the player is reading C5.
        #expect(clarinet.writtenMidiNumber(fromSounding: 70) == 72)
    }

    @Test func transpositionRoundTrips() {
        let clarinet = InstrumentTransposition.bFlatClarinet
        for midi in 50...94 {
            #expect(clarinet.soundingMidiNumber(fromWritten: clarinet.writtenMidiNumber(fromSounding: midi)) == midi)
        }
    }

    @Test func pianoIsNotTransposed() {
        #expect(InstrumentTransposition.concertPitch.writtenMidiNumber(fromSounding: 60) == 60)
        #expect(InstrumentTransposition.concertPitch.soundingMidiNumber(fromWritten: 60) == 60)
    }
}
