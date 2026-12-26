import Testing
import Foundation
import CoreGraphics
@testable import SakuraAgent

// MARK: - Test helpers

/// Short ways to build scores for layout tests (24 divisions per quarter note).
private enum Fixture {
    static let divisions = 24

    static func note(
        _ step: MusicPitchStep, _ octave: Int, alter: Int = 0, start: Int, duration: Int = 24,
        type: MusicNoteType = .quarter, staff: Int = 1, voice: Int = 1, chord: Bool = false,
        tieToNext: Bool = false, tiedFromPrevious: Bool = false, slurStart: Int = 0, slurStop: Int = 0
    ) -> MusicNote {
        var note = MusicNote(
            pitch: MusicPitch(step: step, alter: alter, octave: octave), startDivision: start,
            durationDivisions: duration, voice: voice, staffNumber: staff, noteType: type, dotCount: 0,
            isChordMember: chord, isGraceNote: false, tiesToNext: tieToNext, tiedFromPrevious: tiedFromPrevious
        )
        note.slurStartCount = slurStart
        note.slurStopCount = slurStop
        return note
    }

    static func rest(start: Int = 0, duration: Int = 96, type: MusicNoteType = .whole, staff: Int = 1) -> MusicNote {
        MusicNote(
            pitch: nil, startDivision: start, durationDivisions: duration, voice: 1, staffNumber: staff,
            noteType: type, dotCount: 0, isChordMember: false, isGraceNote: false, tiesToNext: false, tiedFromPrevious: false
        )
    }

    static func measure(
        _ number: Int, _ notes: [MusicNote], keyFifths: Int = 0, beats: Int = 4, beatUnit: Int = 4,
        startsRepeat: Bool = false, endsRepeat: Bool = false, endings: [Int] = [], staves: Int = 1
    ) -> MusicMeasure {
        var clefs: [Int: MusicClef] = [1: .treble]
        if staves > 1 { clefs[2] = .bass }
        return MusicMeasure(
            number: String(number), notes: notes, divisionsPerQuarter: divisions, beatsPerMeasure: beats,
            beatUnit: beatUnit, keyFifths: keyFifths, clefsByStaff: clefs, startsRepeat: startsRepeat,
            endsRepeat: endsRepeat, repeatPlayCount: 2, endingNumbers: endings, tempoBeatsPerMinute: nil
        )
    }

    static func score(_ measures: [MusicMeasure], staves: Int = 1) -> MusicScore {
        MusicScore(
            title: "Test", composer: "", parts: [MusicPart(id: "P1", name: "Piano", staffCount: staves, measures: measures)],
            initialTempoBeatsPerMinute: nil
        )
    }

    /// Four quarter notes C D E F in one measure.
    static func fourQuarters(number: Int = 1, step: MusicPitchStep = .c) -> MusicMeasure {
        measure(number, (0..<4).map { note(step, 4, start: $0 * 24) })
    }
}

// MARK: - Staff geometry

struct StaffGeometryTests {
    private func pitch(_ step: MusicPitchStep, _ octave: Int) -> MusicPitch { MusicPitch(step: step, octave: octave) }

    @Test func trebleClefPlacesLinesAndSpaces() {
        #expect(StaffGeometry.y(for: pitch(.f, 5), clef: .treble) == 0) // top line
        #expect(StaffGeometry.y(for: pitch(.g, 4), clef: .treble) == 3) // the G line the clef curls around
        #expect(StaffGeometry.y(for: pitch(.e, 4), clef: .treble) == 4) // bottom line
        #expect(StaffGeometry.y(for: pitch(.c, 4), clef: .treble) == 5) // first ledger line below
    }

    @Test func bassClefPlacesLinesAndSpaces() {
        #expect(StaffGeometry.y(for: pitch(.a, 3), clef: .bass) == 0) // top line
        #expect(StaffGeometry.y(for: pitch(.f, 3), clef: .bass) == 1) // the F line
        #expect(StaffGeometry.y(for: pitch(.g, 2), clef: .bass) == 4) // bottom line
        #expect(StaffGeometry.y(for: pitch(.c, 4), clef: .bass) == -1) // middle C: ledger line above
    }

    @Test func altoClefPutsMiddleCOnTheMiddleLine() {
        #expect(StaffGeometry.y(for: pitch(.c, 4), clef: .alto) == 2)
        #expect(StaffGeometry.y(for: pitch(.c, 4), clef: .tenor) == 1)
    }

    @Test func ledgerLinesAreOnlyNeededOutsideTheStaff() {
        #expect(StaffGeometry.ledgerLineYs(forNoteY: 5) == [5]) // middle C in treble
        #expect(StaffGeometry.ledgerLineYs(forNoteY: 4.5).isEmpty) // D4: in the space below, no line
        #expect(StaffGeometry.ledgerLineYs(forNoteY: 4).isEmpty)
        #expect(StaffGeometry.ledgerLineYs(forNoteY: -1) == [-1]) // A5
        #expect(StaffGeometry.ledgerLineYs(forNoteY: -3) == [-1, -2, -3]) // C6
        #expect(StaffGeometry.ledgerLineYs(forNoteY: -0.5).isEmpty) // G5: space above the top line
        #expect(StaffGeometry.ledgerLineYs(forNoteY: 6.5) == [5, 6])
    }

    @Test func keySignaturesAlterTheRightLetters() {
        #expect(StaffGeometry.keySignatureAlter(for: .f, fifths: 1) == 1)
        #expect(StaffGeometry.keySignatureAlter(for: .c, fifths: 1) == 0)
        #expect(StaffGeometry.keySignatureAlter(for: .c, fifths: 2) == 1)
        #expect(StaffGeometry.keySignatureAlter(for: .b, fifths: -1) == -1)
        #expect(StaffGeometry.keySignatureAlter(for: .e, fifths: -1) == 0)
        #expect(StaffGeometry.keySignatureAlter(for: .f, fifths: -7) == -1)
        #expect(StaffGeometry.keySignatureAlter(for: .a, fifths: 0) == 0)
    }

    @Test func keySignatureGlyphsSitOnTheConventionalLines() {
        let sharps = StaffGeometry.keySignatureAccidentals(fifths: 3, clef: .treble)
        #expect(sharps.map { $0.y } == [0, 1.5, -0.5]) // F5, C5, G5
        #expect(sharps.allSatisfy { $0.isSharp })
        let flats = StaffGeometry.keySignatureAccidentals(fifths: -2, clef: .treble)
        #expect(flats.map { $0.y } == [2, 0.5]) // B4, E5
        #expect(!flats[0].isSharp)
        let bassSharp = StaffGeometry.keySignatureAccidentals(fifths: 1, clef: .bass)
        #expect(bassSharp.map { $0.y } == [1]) // F3 on the F line
        #expect(StaffGeometry.keySignatureAccidentals(fifths: 0, clef: .treble).isEmpty)
        #expect(StaffGeometry.keySignatureAccidentals(fifths: 9, clef: .treble).count == 7)
        #expect(StaffGeometry.keySignatureAccidentals(fifths: -1, clef: .alto).count == 1)
        #expect(StaffGeometry.keySignatureAccidentals(fifths: 1, clef: .alto).count == 1)
        #expect(StaffGeometry.keySignatureAccidentals(fifths: -1, clef: .bass).map { $0.y } == [3]) // B♭2, second line from the bottom
    }

    @Test func stemsFollowTheEngravingRule() {
        #expect(StaffGeometry.stemPointsUp(forNoteYs: [4])) // low note: up
        #expect(!StaffGeometry.stemPointsUp(forNoteYs: [0])) // high note: down
        #expect(!StaffGeometry.stemPointsUp(forNoteYs: [2])) // middle line: down
        #expect(StaffGeometry.stemPointsUp(forNoteYs: [3, 5])) // farthest note is below
        #expect(!StaffGeometry.stemPointsUp(forNoteYs: []))
    }
}

// MARK: - Layout engine

struct ScoreLayoutEngineTests {
    @Test func emptyScoreHasEmptyLayout() {
        let empty = MusicScore(title: "", composer: "", parts: [], initialTempoBeatsPerMinute: nil)
        #expect(ScoreLayoutEngine.layout(score: empty) == .empty)
        let noMeasures = Fixture.score([])
        #expect(ScoreLayoutEngine.layout(score: noMeasures).notes.isEmpty)
    }

    @Test func fourQuarterNotesAreLaidOutLeftToRightOnOneStaff() {
        let layout = ScoreLayoutEngine.layout(score: Fixture.score([Fixture.fourQuarters()]))
        #expect(layout.systems.count == 1)
        #expect(layout.notes.count == 4)
        let xs = layout.notes.map(\.centerX)
        #expect(xs == xs.sorted())
        #expect(Set(xs).count == 4)
        #expect(layout.staffLines.count == 5)
        // A clef and a 4/4 time signature (two digits) are drawn at the start.
        #expect(layout.glyphs.contains { $0.codepoint == SMuFL.gClef })
        #expect(layout.glyphs.filter { $0.codepoint >= SMuFL.timeSigZero && $0.codepoint <= SMuFL.timeSigZero + 9 }.count == 2)
    }

    @Test func longerNotesGetMoreRoom() {
        let spaced = ScoreLayoutEngine.spacing(forQuarterNotes: 2)
        #expect(spaced > ScoreLayoutEngine.spacing(forQuarterNotes: 1))
        #expect(ScoreLayoutEngine.spacing(forQuarterNotes: 1) > ScoreLayoutEngine.spacing(forQuarterNotes: 0.25))
        // ...but not proportionally: a half note is far less than twice a quarter's room.
        #expect(spaced < 2 * ScoreLayoutEngine.spacing(forQuarterNotes: 1))
    }

    @Test func noteHeightFollowsPitch() {
        let measure = Fixture.measure(1, [
            Fixture.note(.c, 4, start: 0), Fixture.note(.g, 4, start: 24), Fixture.note(.c, 5, start: 48), Fixture.note(.g, 4, start: 72)
        ])
        let layout = ScoreLayoutEngine.layout(score: Fixture.score([measure]))
        let ys = layout.notes.map(\.centerY)
        #expect(ys[1] < ys[0]) // G4 above C4 (smaller y is higher)
        #expect(ys[2] < ys[1])
        #expect(ys[1] == ys[3])
    }

    @Test func manyMeasuresWrapIntoSystemsWithoutLosingAny() {
        let measures = (1...12).map { Fixture.fourQuarters(number: $0) }
        var options = ScoreLayoutOptions()
        options.availableWidth = 50
        let layout = ScoreLayoutEngine.layout(score: Fixture.score(measures), options: options)
        #expect(layout.systems.count > 1)
        #expect(layout.systems.first?.firstMeasureIndex == 0)
        #expect(layout.systems.last?.lastMeasureIndex == 11)
        for (previous, next) in zip(layout.systems, layout.systems.dropFirst()) {
            #expect(next.firstMeasureIndex == previous.lastMeasureIndex + 1)
            #expect(next.topY > previous.bottomY)
        }
        #expect(layout.notes.count == 48)
        #expect(layout.height > layout.systems.last?.bottomY ?? 0)
    }

    @Test func fullSystemsFillTheWidthButTheLastOneIsLeftShort() {
        let measures = (1...10).map { Fixture.fourQuarters(number: $0) }
        var options = ScoreLayoutOptions()
        options.availableWidth = 60
        let layout = ScoreLayoutEngine.layout(score: Fixture.score(measures), options: options)
        let first = layout.systems[0]
        #expect(first.rightX > 60 * 0.8)
        #expect(first.rightX <= 60 * 1.6 + 1)
    }

    @Test func grandStaffHasABraceAndAStaffBelow() {
        let treble = Fixture.note(.c, 5, start: 0, duration: 96, type: .whole)
        let bass = Fixture.note(.c, 3, start: 0, duration: 96, type: .whole, staff: 2)
        let layout = ScoreLayoutEngine.layout(score: Fixture.score([Fixture.measure(1, [treble, bass], staves: 2)], staves: 2))
        #expect(layout.braces.count == 1)
        #expect(layout.staffLines.count == 10)
        #expect(layout.glyphs.contains { $0.codepoint == SMuFL.fClef })
        let upper = layout.notes.first { $0.id.noteIndex == 0 }
        let lower = layout.notes.first { $0.id.noteIndex == 1 }
        #expect((lower?.centerY ?? 0) > (upper?.centerY ?? 0))
        #expect(layout.systems.first.map { $0.bottomY - $0.topY } ?? 0 > 10)
    }

    @Test func accidentalsAppearOnlyWhenTheyChangeWhatIsInForce() {
        // C♯ in C major needs a sharp; the second C♯ in the same measure does not; the C♮ after it does.
        let measure = Fixture.measure(1, [
            Fixture.note(.c, 4, alter: 1, start: 0), Fixture.note(.c, 4, alter: 1, start: 24),
            Fixture.note(.c, 4, alter: 0, start: 48), Fixture.note(.d, 4, start: 72)
        ])
        let layout = ScoreLayoutEngine.layout(score: Fixture.score([measure]))
        let accidentals = layout.notes.map { $0.accidental?.codepoint }
        #expect(accidentals == [SMuFL.accidentalSharp, nil, SMuFL.accidentalNatural, nil])
    }

    @Test func keySignatureSuppliesAccidentalsAndResetsEachMeasure() {
        // In A major (3 sharps) C♯ needs no accidental, but C♮ does.
        let aMajor = Fixture.measure(1, [Fixture.note(.c, 4, alter: 1, start: 0), Fixture.note(.c, 4, alter: 0, start: 24)], keyFifths: 3)
        // The natural does not carry into the next measure.
        let next = Fixture.measure(2, [Fixture.note(.c, 4, alter: 1, start: 0)], keyFifths: 3)
        let layout = ScoreLayoutEngine.layout(score: Fixture.score([aMajor, next]))
        #expect(layout.notes[0].accidental == nil)
        #expect(layout.notes[1].accidental?.codepoint == SMuFL.accidentalNatural)
        #expect(layout.notes[2].accidental == nil)
        // The key signature itself: three sharps drawn once at the system start.
        #expect(layout.glyphs.filter { $0.codepoint == SMuFL.accidentalSharp }.count == 3)
    }

    @Test func tiedNoteDoesNotRepeatItsAccidental() {
        let first = Fixture.measure(1, [Fixture.note(.f, 4, alter: 1, start: 72, tieToNext: true)])
        let second = Fixture.measure(2, [Fixture.note(.f, 4, alter: 1, start: 0, tiedFromPrevious: true)])
        let layout = ScoreLayoutEngine.layout(score: Fixture.score([first, second]))
        #expect(layout.notes[0].accidental != nil)
        #expect(layout.notes[1].accidental == nil)
    }

    @Test func chordSecondsAreOffsetToTheOtherSideOfTheStem() {
        // C4 and D4 sounded together (a second): one notehead must move sideways.
        let chord = Fixture.measure(1, [Fixture.note(.c, 4, start: 0), Fixture.note(.d, 4, start: 0, chord: true)])
        let layout = ScoreLayoutEngine.layout(score: Fixture.score([chord]))
        let xs = Set(layout.notes.map(\.glyph.x))
        #expect(xs.count == 2)
        // C4 and E4 (a third) share a column.
        let third = Fixture.measure(1, [Fixture.note(.c, 4, start: 0), Fixture.note(.e, 4, start: 0, chord: true)])
        #expect(Set(ScoreLayoutEngine.layout(score: Fixture.score([third])).notes.map(\.glyph.x)).count == 1)
    }

    @Test func middleCGetsItsOwnLedgerLine() {
        let layout = ScoreLayoutEngine.layout(score: Fixture.score([Fixture.measure(1, [Fixture.note(.c, 4, start: 0)])]))
        #expect(layout.notes[0].ledgerLines.count == 1)
        let high = ScoreLayoutEngine.layout(score: Fixture.score([Fixture.measure(1, [Fixture.note(.c, 6, start: 0)])]))
        #expect(high.notes[0].ledgerLines.count == 2) // C6 sits on the second ledger line above
    }

    @Test func stemsPointAwayFromTheMiddleOfTheStaff() {
        let low = ScoreLayoutEngine.layout(score: Fixture.score([Fixture.measure(1, [Fixture.note(.c, 4, start: 0)])]))
        let lowStem = low.stems[0]
        #expect(lowStem.endY < lowStem.startY) // up
        let high = ScoreLayoutEngine.layout(score: Fixture.score([Fixture.measure(1, [Fixture.note(.a, 5, start: 0)])]))
        let highStem = high.stems[0]
        #expect(highStem.endY > highStem.startY) // down
        // Whole notes have no stem.
        let whole = ScoreLayoutEngine.layout(score: Fixture.score([Fixture.measure(1, [Fixture.note(.c, 5, start: 0, duration: 96, type: .whole)])]))
        #expect(whole.stems.isEmpty)
    }

    @Test func eighthNotesBeamInPairsPerBeat() {
        let eighths = (0..<8).map { Fixture.note(.e, 5, start: $0 * 12, duration: 12, type: .eighth) }
        let layout = ScoreLayoutEngine.layout(score: Fixture.score([Fixture.measure(1, eighths)]))
        #expect(layout.beams.count == 4) // one beam per beat
        #expect(layout.stems.count == 8)
        // Beamed notes have no flags.
        #expect(!layout.glyphs.contains { $0.codepoint == SMuFL.flag8thUp || $0.codepoint == SMuFL.flag8thUp + 1 })
    }

    @Test func sixteenthsGetASecondBeam() {
        let sixteenths = (0..<4).map { Fixture.note(.e, 5, start: $0 * 6, duration: 6, type: .sixteenth) }
        let rest = Fixture.rest(start: 24, duration: 72, type: .half)
        let layout = ScoreLayoutEngine.layout(score: Fixture.score([Fixture.measure(1, sixteenths + [rest])]))
        #expect(layout.beams.count == 2)
    }

    @Test func aLoneEighthNoteGetsAFlagNotABeam() {
        let layout = ScoreLayoutEngine.layout(score: Fixture.score([
            Fixture.measure(1, [Fixture.note(.e, 5, start: 0, duration: 12, type: .eighth), Fixture.rest(start: 12, duration: 12, type: .eighth)])
        ]))
        #expect(layout.beams.isEmpty)
        #expect(layout.glyphs.contains { $0.codepoint == SMuFL.flag8thUp + 1 }) // E5 stem points down
    }

    @Test func beamsStayInsideTheirBeatInCompoundTime() {
        // 6/8: six eighths beam in two groups of three.
        let eighths = (0..<6).map { Fixture.note(.e, 5, start: $0 * 12, duration: 12, type: .eighth) }
        let layout = ScoreLayoutEngine.layout(score: Fixture.score([Fixture.measure(1, eighths, beats: 6, beatUnit: 8)]))
        #expect(layout.beams.count == 2)
    }

    @Test func aWholeMeasureRestIsCenteredInTheMeasure() {
        let layout = ScoreLayoutEngine.layout(score: Fixture.score([Fixture.measure(1, [Fixture.rest()])]))
        let rest = layout.notes[0]
        #expect(rest.isRest)
        #expect(rest.glyph.codepoint == SMuFL.restWhole)
        let system = layout.systems[0]
        #expect(rest.centerX > system.leftX + 5)
        #expect(rest.centerX < system.rightX - 1)
    }

    @Test func restsUseTheirOwnGlyphs() {
        let rests = [
            Fixture.rest(start: 0, duration: 48, type: .half), Fixture.rest(start: 48, duration: 24, type: .quarter),
            Fixture.rest(start: 72, duration: 12, type: .eighth), Fixture.rest(start: 84, duration: 12, type: .eighth)
        ]
        let layout = ScoreLayoutEngine.layout(score: Fixture.score([Fixture.measure(1, rests)]))
        #expect(layout.notes.map(\.glyph.codepoint) == [SMuFL.restHalf, SMuFL.restQuarter, SMuFL.rest8th, SMuFL.rest8th])
    }

    @Test func tiesJoinNotesOfTheSamePitchAcrossMeasures() {
        let first = Fixture.measure(1, [Fixture.note(.g, 4, start: 72, tieToNext: true)])
        let second = Fixture.measure(2, [Fixture.note(.g, 4, start: 0, tiedFromPrevious: true)])
        let layout = ScoreLayoutEngine.layout(score: Fixture.score([first, second]))
        #expect(layout.arcs.count == 1)
        #expect(layout.arcs[0].isTie)
        #expect(layout.arcs[0].endX > layout.arcs[0].startX)
    }

    @Test func aTieAcrossASystemBreakIsDrawnAsTwoHalves() {
        var measures = (1...6).map { Fixture.fourQuarters(number: $0) }
        measures[3] = Fixture.measure(4, [Fixture.note(.c, 4, start: 72, tieToNext: true)])
        measures[4] = Fixture.measure(5, [Fixture.note(.c, 4, start: 0, tiedFromPrevious: true)])
        var options = ScoreLayoutOptions()
        options.availableWidth = 42
        let layout = ScoreLayoutEngine.layout(score: Fixture.score(measures), options: options)
        let tieSystemOfFour = layout.systems.firstIndex { $0.lastMeasureIndex == 3 }
        // Only meaningful when the break actually fell between measures 4 and 5.
        if tieSystemOfFour != nil {
            #expect(layout.arcs.filter(\.isTie).count == 2)
        } else {
            #expect(layout.arcs.filter(\.isTie).count == 1)
        }
    }

    @Test func slursConnectTheirStartAndEnd() {
        let measure = Fixture.measure(1, [
            Fixture.note(.c, 4, start: 0, slurStart: 1), Fixture.note(.d, 4, start: 24),
            Fixture.note(.e, 4, start: 48, slurStop: 1), Fixture.note(.f, 4, start: 72)
        ])
        let layout = ScoreLayoutEngine.layout(score: Fixture.score([measure]))
        #expect(layout.arcs.count == 1)
        #expect(!layout.arcs[0].isTie)
        #expect(layout.arcs[0].bulge != 0)
    }

    @Test func differentPitchesAreNotTied() {
        let first = Fixture.measure(1, [Fixture.note(.g, 4, start: 72, tieToNext: true)])
        let second = Fixture.measure(2, [Fixture.note(.a, 4, start: 0, tiedFromPrevious: true)])
        #expect(ScoreLayoutEngine.layout(score: Fixture.score([first, second])).arcs.isEmpty)
    }

    @Test func repeatSignsDrawDotsAndBarlines() {
        let measures = [
            Fixture.measure(1, [Fixture.rest()], startsRepeat: true),
            Fixture.measure(2, [Fixture.rest()], endsRepeat: true)
        ]
        let layout = ScoreLayoutEngine.layout(score: Fixture.score(measures))
        #expect(layout.repeatDots.count == 4) // two dots at each end
        #expect(layout.barlines.contains { $0.thickness == SMuFL.thickBarlineThickness })
    }

    @Test func endingsGetBracketsAndNumbers() {
        let measures = [
            Fixture.measure(1, [Fixture.rest()], endsRepeat: true, endings: [1]),
            Fixture.measure(2, [Fixture.rest()], endings: [2])
        ]
        let layout = ScoreLayoutEngine.layout(score: Fixture.score(measures))
        #expect(layout.texts.contains { $0.text == "1." })
        #expect(layout.texts.contains { $0.text == "2." })
        #expect(layout.endingBrackets.count >= 4)
    }

    @Test func measureNumberLabelsStartEachSystem() {
        let layout = ScoreLayoutEngine.layout(score: Fixture.score((1...3).map { Fixture.fourQuarters(number: $0) }))
        #expect(layout.texts.first?.text == "1")
        var options = ScoreLayoutOptions()
        options.showsMeasureNumbers = false
        #expect(ScoreLayoutEngine.layout(score: Fixture.score([Fixture.fourQuarters()]), options: options).texts.isEmpty)
    }

    @Test func finalMeasureGetsAThickClosingBarline() {
        let layout = ScoreLayoutEngine.layout(score: Fixture.score([Fixture.fourQuarters()]))
        #expect(layout.barlines.contains { $0.thickness == SMuFL.thickBarlineThickness })
    }

    @Test func keyAndTimeChangesAreAnnouncedMidSystem() {
        let first = Fixture.fourQuarters(number: 1)
        let second = Fixture.measure(2, (0..<3).map { Fixture.note(.c, 4, start: $0 * 24) }, keyFifths: 2, beats: 3)
        let layout = ScoreLayoutEngine.layout(score: Fixture.score([first, second]))
        #expect(layout.glyphs.filter { $0.codepoint == SMuFL.accidentalSharp }.count == 2) // new key signature
        // 4/4 at the start (4 and 4) plus 3/4 at the change (3 and 4): four digits twice.
        #expect(layout.glyphs.filter { $0.codepoint >= SMuFL.timeSigZero && $0.codepoint <= SMuFL.timeSigZero + 9 }.count == 4)
    }

    @Test func cursorPositionsFollowTheNotes() {
        let layout = ScoreLayoutEngine.layout(score: Fixture.score([Fixture.fourQuarters()]))
        let start = layout.position(ofMeasure: 0, quarterOffset: 0)
        let third = layout.position(ofMeasure: 0, quarterOffset: 2)
        let between = layout.position(ofMeasure: 0, quarterOffset: 2.4)
        #expect(start != nil)
        #expect((third?.x ?? 0) > (start?.x ?? 0))
        #expect(between?.x == third?.x)
        #expect(layout.position(ofMeasure: 5, quarterOffset: 0) == nil)
    }

    @Test func hitTestingFindsTheNoteUnderAPoint() {
        let layout = ScoreLayoutEngine.layout(score: Fixture.score([Fixture.fourQuarters()]))
        let second = layout.notes[1]
        #expect(layout.noteID(at: CGPoint(x: second.centerX, y: second.centerY)) == second.id)
        #expect(layout.noteID(at: CGPoint(x: -50, y: -50)) == nil)
    }

    @Test func everyNoteHasAnAccessibilityDescription() {
        let measure = Fixture.measure(3, [Fixture.note(.c, 4, alter: 1, start: 0), Fixture.rest(start: 24, duration: 72, type: .half)])
        let layout = ScoreLayoutEngine.layout(score: Fixture.score([measure]))
        #expect(layout.notes[0].accessibilityDescription.contains("C♯4"))
        #expect(layout.notes[0].accessibilityDescription.contains("3"))
        #expect(!layout.notes[1].accessibilityDescription.isEmpty)
    }

    @Test func graceNotesComeBeforeTheirMainNoteAndAreSmaller() {
        var grace = Fixture.note(.d, 5, start: 0, duration: 0, type: .eighth)
        grace = MusicNote(
            pitch: grace.pitch, startDivision: 0, durationDivisions: 0, voice: 1, staffNumber: 1, noteType: .eighth,
            dotCount: 0, isChordMember: false, isGraceNote: true, tiesToNext: false, tiedFromPrevious: false
        )
        let main = Fixture.note(.c, 5, start: 0)
        let layout = ScoreLayoutEngine.layout(score: Fixture.score([Fixture.measure(1, [grace, main])]))
        let graceNote = layout.notes.first { $0.isGraceNote }
        let mainNote = layout.notes.first { !$0.isGraceNote }
        #expect((graceNote?.centerX ?? 1) < (mainNote?.centerX ?? 0))
        #expect(graceNote?.glyph.scale == 0.66)
    }

    @Test func twoVoicesOnOneStaffGetOppositeStems() {
        let upper = Fixture.note(.c, 5, start: 0, voice: 1)
        let lower = Fixture.note(.c, 5, start: 0, voice: 2)
        let layout = ScoreLayoutEngine.layout(score: Fixture.score([Fixture.measure(1, [upper, lower])]))
        #expect(layout.stems.count == 2)
        let directions = Set(layout.stems.map { $0.endY < $0.startY })
        #expect(directions == [true, false])
    }

    @Test func eachPartGetsItsOwnStaves() {
        let partMeasures = [Fixture.fourQuarters()]
        let score = MusicScore(
            title: "Duet", composer: "", parts: [
                MusicPart(id: "P1", name: "Clarinet", staffCount: 1, measures: partMeasures),
                MusicPart(id: "P2", name: "Piano", staffCount: 1, measures: partMeasures)
            ], initialTempoBeatsPerMinute: nil
        )
        let layout = ScoreLayoutEngine.layout(score: score)
        #expect(layout.staffLines.count == 10)
        #expect(layout.braces.isEmpty)
        #expect(layout.notes.count == 8)
    }

    @Test func notesWithoutATypeGetOneFromTheirLength() {
        let typeless = [
            Fixture.note(.c, 5, start: 0, duration: 96, type: .whole), Fixture.note(.c, 5, start: 96, duration: 48, type: .half)
        ]
        let withoutTypes = typeless.map { note in
            MusicNote(
                pitch: note.pitch, startDivision: note.startDivision, durationDivisions: note.durationDivisions, voice: 1,
                staffNumber: 1, noteType: nil, dotCount: 0, isChordMember: false, isGraceNote: false,
                tiesToNext: false, tiedFromPrevious: false
            )
        }
        let layout = ScoreLayoutEngine.layout(score: Fixture.score([Fixture.measure(1, [withoutTypes[0]], beats: 4), Fixture.measure(2, [withoutTypes[1]])]))
        #expect(layout.notes[0].glyph.codepoint == SMuFL.noteheadWhole)
        #expect(layout.notes[1].glyph.codepoint == SMuFL.noteheadHalf)
        #expect(ScoreLayoutBuilder.resolvedType(of: withoutTypes[0], durationInQuarters: 0.3) == .sixteenth)
        #expect(ScoreLayoutBuilder.resolvedType(of: withoutTypes[0], durationInQuarters: 0.1) == .thirtySecond)
        #expect(ScoreLayoutBuilder.resolvedType(of: withoutTypes[0], durationInQuarters: 0.6) == .eighth)
        #expect(ScoreLayoutBuilder.resolvedType(of: withoutTypes[0], durationInQuarters: 1.5) == .quarter)
    }

    @Test func dottedNotesGetDots() {
        let dotted = MusicNote(
            pitch: MusicPitch(step: .g, octave: 4), startDivision: 0, durationDivisions: 36, voice: 1, staffNumber: 1,
            noteType: .quarter, dotCount: 1, isChordMember: false, isGraceNote: false, tiesToNext: false, tiedFromPrevious: false
        )
        let layout = ScoreLayoutEngine.layout(score: Fixture.score([Fixture.measure(1, [dotted])]))
        #expect(layout.notes[0].dots.count == 1)
        // G4 sits on a line, so its dot is raised into the space above.
        #expect(layout.notes[0].dots[0].y < layout.notes[0].centerY)
    }

    @Test func accidentalCodepointsCoverEveryAlteration() {
        #expect(ScoreLayoutBuilder.accidentalCodepoint(for: -2) == SMuFL.accidentalDoubleFlat)
        #expect(ScoreLayoutBuilder.accidentalCodepoint(for: -1) == SMuFL.accidentalFlat)
        #expect(ScoreLayoutBuilder.accidentalCodepoint(for: 0) == SMuFL.accidentalNatural)
        #expect(ScoreLayoutBuilder.accidentalCodepoint(for: 1) == SMuFL.accidentalSharp)
        #expect(ScoreLayoutBuilder.accidentalCodepoint(for: 2) == SMuFL.accidentalDoubleSharp)
    }

    @Test func furEliseLaysOutIntoManySystems() async throws {
        let score = try await BundledSampleScores.load(BundledSampleScores.all[0])
        let layout = ScoreLayoutEngine.layout(score: score)
        #expect(layout.systems.count >= 8)
        #expect(layout.braces.count == layout.systems.count)
        #expect(layout.notes.count == score.parts[0].measures.reduce(0) { $0 + $1.notes.count })
        #expect(layout.height > 100)
    }

    @Test func layoutIsDeterministic() {
        let score = Fixture.score((1...6).map { Fixture.fourQuarters(number: $0) })
        #expect(ScoreLayoutEngine.layout(score: score) == ScoreLayoutEngine.layout(score: score))
    }

    @Test func arraySafeSubscriptReturnsNilOutOfRange() {
        let values = [1, 2, 3]
        #expect(values[safe: 1] == 2)
        #expect(values[safe: 3] == nil)
        #expect(values[safe: -1] == nil)
    }
}
