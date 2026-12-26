import Testing
import Foundation
@testable import SakuraAgent

struct MusicPitchTests {
    @Test func middleCIsMidiSixty() {
        #expect(MusicPitch(step: .c, octave: 4).midiNumber == 60)
    }

    @Test func concertPitchAIsMidiSixtyNine() {
        #expect(MusicPitch(step: .a, octave: 4).midiNumber == 69)
    }

    @Test func sharpsAndFlatsShiftByOneSemitone() {
        #expect(MusicPitch(step: .d, alter: 1, octave: 5).midiNumber == 75)
        #expect(MusicPitch(step: .b, alter: -1, octave: 3).midiNumber == 58)
    }

    @Test func lowestAndHighestPianoKeys() {
        #expect(MusicPitch(step: .a, octave: 0).midiNumber == 21)
        #expect(MusicPitch(step: .c, octave: 8).midiNumber == 108)
    }

    @Test func displayNamesUseAccidentalSymbols() {
        #expect(MusicPitch(step: .c, alter: 1, octave: 4).displayName == "C♯4")
        #expect(MusicPitch(step: .b, alter: -1, octave: 3).displayName == "B♭3")
        #expect(MusicPitch(step: .e, octave: 5).displayName == "E5")
    }

    @Test func diatonicPositionIgnoresAccidentals() {
        let natural = MusicPitch(step: .f, octave: 4)
        let sharp = MusicPitch(step: .f, alter: 1, octave: 4)
        #expect(natural.diatonicPosition == sharp.diatonicPosition)
        #expect(MusicPitch(step: .d, octave: 4).diatonicPosition - MusicPitch(step: .c, octave: 4).diatonicPosition == 1)
    }

    @Test func midiRoundTripPreservesTheNumber() {
        for midiNumber in 21...108 {
            #expect(MusicPitch.fromMidiNumber(midiNumber).midiNumber == midiNumber)
        }
    }

    @Test func fromMidiNumberSpellsBlackKeysWithSharps() {
        #expect(MusicPitch.fromMidiNumber(61) == MusicPitch(step: .c, alter: 1, octave: 4))
        #expect(MusicPitch.fromMidiNumber(60) == MusicPitch(step: .c, octave: 4))
    }
}
