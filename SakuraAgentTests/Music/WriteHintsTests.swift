import Testing
import Foundation
@testable import SakuraAgent

struct WriteHintsTests {
    private func score(_ pitches: [MusicPitch]) throws -> MusicScore {
        var editor = ScoreEditor.blank(measureCount: 2)
        for (index, pitch) in pitches.enumerated() {
            _ = try editor.place(.note(.quarter, dots: 0), pitch: pitch, measure: index / 4, staff: 1, startDivision: (index % 4) * 4).get()
        }
        return editor.score
    }

    // MARK: Hints

    @Test func theNameLevelNamesTheNoteAndSaysSharpOrFlat() {
        let flat = WriteHintModel.hint(soundingMidi: 64, cents: -20, level: .pitchName, transposition: .concertPitch, clef: .treble)
        let sharp = WriteHintModel.hint(soundingMidi: 64, cents: 20, level: .pitchName, transposition: .concertPitch, clef: .treble)
        let plain = WriteHintModel.hint(soundingMidi: 64, cents: 3, level: .pitchName, transposition: .concertPitch, clef: .treble)
        #expect(flat?.contains("E4") == true)
        #expect(flat != sharp)
        #expect(plain?.contains("E4") == true)
        #expect(plain != flat)
    }

    @Test func aClarinetHintSpeaksInTheWrittenNote() {
        // A sounding D4 is a written E4 for a B-flat clarinet.
        let hint = WriteHintModel.hint(soundingMidi: 62, cents: 0, level: .pitchName, transposition: .bFlatClarinet, clef: .treble)
        #expect(hint?.contains("E4") == true)
    }

    @Test func theRegionLevelNeverNamesTheLetter() {
        let hint = WriteHintModel.hint(soundingMidi: 64, cents: 0, level: .staffRegion, transposition: .concertPitch, clef: .treble)
        #expect(hint != nil)
        #expect(hint?.contains("E4") == false)
    }

    @Test func regionsFollowTheClef() {
        let high = MusicPitch(step: .c, octave: 6)
        let low = MusicPitch(step: .c, octave: 4)
        #expect(WriteHintModel.regionWords(for: high, clef: .treble) != WriteHintModel.regionWords(for: low, clef: .treble))
        #expect(WriteHintModel.regionWords(for: low, clef: .treble) != WriteHintModel.regionWords(for: low, clef: .bass))
        let middle = WriteHintModel.regionWords(for: MusicPitch(step: .b, octave: 4), clef: .treble)
        let top = WriteHintModel.regionWords(for: MusicPitch(step: .f, octave: 5), clef: .treble)
        #expect(middle != top)
    }

    @Test func noHintAtTheLightestLevelOrWithoutANote() {
        #expect(WriteHintModel.hint(soundingMidi: 64, cents: 0, level: .checkOnly, transposition: .concertPitch, clef: .treble) == nil)
        #expect(WriteHintModel.hint(soundingMidi: nil, cents: 0, level: .pitchName, transposition: .concertPitch, clef: .treble) == nil)
    }

    @Test func levelsFadeAndStayInRange() {
        #expect(WriteHintLevel.pitchName.lighter == .staffRegion)
        #expect(WriteHintLevel.checkOnly.lighter == .checkOnly)
        #expect(WriteHintLevel.pitchName.heavier == .pitchName)
        #expect(WriteHintLevel.checkOnly.heavier == .staffRegion)
        #expect(Set(WriteHintLevel.allCases.map(\.displayName)).count == 3)
    }

    @Test func lowNotesOnATrebleStaffSuggestTheBassClef() {
        #expect(WriteHintModel.clefNudge(heardWrittenMidis: [43, 45, 47, 48, 40], clef: .treble) != nil)
        #expect(WriteHintModel.clefNudge(heardWrittenMidis: [64, 65, 67, 69], clef: .treble) == nil)
        #expect(WriteHintModel.clefNudge(heardWrittenMidis: [72, 74, 76, 79, 81], clef: .bass) != nil)
        #expect(WriteHintModel.clefNudge(heardWrittenMidis: [43, 45], clef: .treble) == nil)
    }

    // MARK: Check

    @Test func whatWasWrittenAndPlayedMatches() throws {
        let written = try score([MusicPitch(step: .c, octave: 4), MusicPitch(step: .d, octave: 4), MusicPitch(step: .e, octave: 4)])
        let items = WriteChecker.check(score: written, heardSoundingMidis: [60, 62, 64], transposition: .concertPitch)
        #expect(items.count == 3)
        #expect(items.allSatisfy { $0.isMatch })
        #expect(WriteChecker.sentence(for: items[0]) == nil)
    }

    @Test func aWrongNoteIsReportedAsPlayedVersusWritten() throws {
        let written = try score([MusicPitch(step: .c, octave: 4), MusicPitch(step: .f, octave: 4)])
        let items = WriteChecker.check(score: written, heardSoundingMidis: [60, 64], transposition: .concertPitch)
        guard case .differs(let pitch, let played, _) = items[1] else { Issue.record("expected a difference"); return }
        #expect(pitch == MusicPitch(step: .f, octave: 4))
        #expect(played == 64)
        let sentence = WriteChecker.sentence(for: items[1])
        #expect(sentence?.contains("E4") == true)
        #expect(sentence?.contains("F4") == true)
    }

    @Test func aMissingPlayedNoteDoesNotShiftTheRest() throws {
        let written = try score([MusicPitch(step: .c, octave: 4), MusicPitch(step: .d, octave: 4), MusicPitch(step: .e, octave: 4)])
        let items = WriteChecker.check(score: written, heardSoundingMidis: [60, 64], transposition: .concertPitch)
        #expect(items.filter(\.isMatch).count == 2)
        #expect(items.contains { if case .notPlayed = $0 { return true } else { return false } })
    }

    @Test func anExtraPlayedNoteIsNotWritten() throws {
        let written = try score([MusicPitch(step: .c, octave: 4)])
        let items = WriteChecker.check(score: written, heardSoundingMidis: [60, 67], transposition: .concertPitch)
        #expect(items.contains { if case .notWritten(let midi) = $0 { return midi == 67 } else { return false } })
    }

    @Test func aClarinetIsCheckedAgainstWrittenPitch() throws {
        let written = try score([MusicPitch(step: .e, octave: 4)])
        // The clarinet sounds D4 (62) for a written E4.
        let items = WriteChecker.check(score: written, heardSoundingMidis: [62], transposition: .bFlatClarinet)
        #expect(items.allSatisfy { $0.isMatch })
    }

    @Test func theCheckNeverChangesTheScore() throws {
        let written = try score([MusicPitch(step: .c, octave: 4)])
        _ = WriteChecker.check(score: written, heardSoundingMidis: [99], transposition: .concertPitch)
        #expect(written == (try score([MusicPitch(step: .c, octave: 4)])))
    }

    @Test func theSummaryCountsMatchesAgainstWrittenNotes() throws {
        let written = try score([MusicPitch(step: .c, octave: 4), MusicPitch(step: .d, octave: 4)])
        let items = WriteChecker.check(score: written, heardSoundingMidis: [60, 65], transposition: .concertPitch)
        #expect(WriteChecker.summary(of: items).contains("1"))
        #expect(WriteChecker.summary(of: items).contains("2"))
    }
}
