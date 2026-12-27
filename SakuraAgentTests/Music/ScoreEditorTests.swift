import Testing
import Foundation
@testable import SakuraAgent

struct ScoreEditorTests {
    private func notes(_ editor: ScoreEditor, measure: Int = 0, staff: Int = 1) -> [MusicNote] {
        editor.score.parts[0].measures[measure].notes.filter { $0.staffNumber == staff }
    }

    private func total(_ notes: [MusicNote]) -> Int { notes.filter { !$0.isChordMember }.map(\.durationDivisions).reduce(0, +) }

    @Test func aBlankScoreHasEmptyMeasuresOfRests() {
        let editor = ScoreEditor.blank(measureCount: 3)
        #expect(editor.score.measureCount == 3)
        #expect(notes(editor).allSatisfy { $0.isRest })
        #expect(total(notes(editor)) == 16)
    }

    @Test func aGrandStaffHasTwoStavesWithTheirClefs() {
        let editor = ScoreEditor.blank(isGrandStaff: true)
        #expect(editor.score.parts[0].staffCount == 2)
        #expect(editor.score.parts[0].measures[0].clefsByStaff[2] == .bass)
        #expect(total(notes(editor, staff: 2)) == 16)
    }

    @Test func placingANoteReplacesRestsAndKeepsTheMeasureFull() throws {
        var editor = ScoreEditor.blank()
        let id = try editor.place(.note(.quarter, dots: 0), pitch: MusicPitch(step: .e, octave: 4), measure: 0, staff: 1, startDivision: 4).get()
        let placed = editor.score.parts[0].measures[0].notes[id.noteIndex]
        #expect(placed.pitch == MusicPitch(step: .e, octave: 4))
        #expect(placed.startDivision == 4)
        #expect(total(notes(editor)) == 16)
        #expect(notes(editor).filter { !$0.isRest }.count == 1)
    }

    @Test func aNoteThatRunsPastTheMeasureIsRefused() {
        var editor = ScoreEditor.blank()
        let result = editor.place(.note(.half, dots: 0), pitch: MusicPitch(step: .c, octave: 5), measure: 0, staff: 1, startDivision: 12)
        #expect(result == .failure(.doesNotFit))
        #expect(!editor.canUndo)
    }

    @Test func aNoteOverAnotherReplacesIt() throws {
        var editor = ScoreEditor.blank()
        _ = try editor.place(.note(.half, dots: 0), pitch: MusicPitch(step: .c, octave: 5), measure: 0, staff: 1, startDivision: 0).get()
        _ = try editor.place(.note(.quarter, dots: 0), pitch: MusicPitch(step: .d, octave: 5), measure: 0, staff: 1, startDivision: 4).get()
        let sounding = notes(editor).filter { !$0.isRest }
        #expect(sounding.map(\.pitch?.step) == [.d])
        #expect(total(notes(editor)) == 16)
    }

    @Test func aDottedNoteIsOneAndAHalfTimesLonger() {
        #expect(WritablePiece.note(.quarter, dots: 1).durationDivisions == 6)
        #expect(WritablePiece.note(.half, dots: 1).durationDivisions == 12)
        #expect(WritablePiece.rest(.eighth, dots: 0).durationDivisions == 2)
    }

    @Test func twoNotesOfTheSameLengthAtTheSamePlaceMakeAChord() throws {
        var editor = ScoreEditor.blank()
        _ = try editor.place(.note(.quarter, dots: 0), pitch: MusicPitch(step: .c, octave: 4), measure: 0, staff: 1, startDivision: 0).get()
        _ = try editor.place(.note(.quarter, dots: 0), pitch: MusicPitch(step: .e, octave: 4), measure: 0, staff: 1, startDivision: 0).get()
        let sounding = notes(editor).filter { !$0.isRest }
        #expect(sounding.count == 2)
        #expect(sounding.filter(\.isChordMember).count == 1)
        #expect(total(notes(editor)) == 16)
    }

    @Test func removingANoteLeavesARest() throws {
        var editor = ScoreEditor.blank()
        let id = try editor.place(.note(.quarter, dots: 0), pitch: MusicPitch(step: .g, octave: 4), measure: 0, staff: 1, startDivision: 0).get()
        try editor.remove(id).get()
        #expect(notes(editor).allSatisfy { $0.isRest })
        #expect(total(notes(editor)) == 16)
    }

    @Test func anAccidentalChangesOnlyThatNote() throws {
        var editor = ScoreEditor.blank()
        let id = try editor.place(.note(.quarter, dots: 0), pitch: MusicPitch(step: .f, octave: 4), measure: 0, staff: 1, startDivision: 0).get()
        try editor.setAccidental(1, for: id).get()
        #expect(editor.score.parts[0].measures[0].notes[id.noteIndex].pitch == MusicPitch(step: .f, alter: 1, octave: 4))
        #expect(throws: ScoreEditError.noSuchNote) { try editor.setAccidental(1, for: ScoreNoteID(partIndex: 0, measureIndex: 9, noteIndex: 0)).get() }
    }

    @Test func undoAndRedoStepThroughChanges() throws {
        var editor = ScoreEditor.blank()
        _ = try editor.place(.note(.quarter, dots: 0), pitch: MusicPitch(step: .a, octave: 4), measure: 0, staff: 1, startDivision: 0).get()
        editor.undo()
        #expect(notes(editor).allSatisfy { $0.isRest })
        #expect(editor.canRedo)
        editor.redo()
        #expect(notes(editor).contains { !$0.isRest })
    }

    @Test func aStaffPositionBecomesAPitchByClef() {
        // Treble: the top line is F5, the bottom line E4, the first ledger line below is C4.
        #expect(ScoreEditor.pitch(atY: 0, clef: .treble, keyFifths: 0) == MusicPitch(step: .f, octave: 5))
        #expect(ScoreEditor.pitch(atY: 4, clef: .treble, keyFifths: 0) == MusicPitch(step: .e, octave: 4))
        #expect(ScoreEditor.pitch(atY: 5, clef: .treble, keyFifths: 0) == MusicPitch(step: .c, octave: 4))
        // Bass: the top line is A3.
        #expect(ScoreEditor.pitch(atY: 0, clef: .bass, keyFifths: 0) == MusicPitch(step: .a, octave: 3))
        // The nearest line or space wins.
        #expect(ScoreEditor.pitch(atY: 0.2, clef: .treble, keyFifths: 0) == MusicPitch(step: .f, octave: 5))
    }

    @Test func theKeySignatureAndAnExplicitAccidentalDecideTheAlteration() {
        #expect(ScoreEditor.pitch(atY: 0, clef: .treble, keyFifths: 1).alter == 1)
        #expect(ScoreEditor.pitch(atY: 0, clef: .treble, keyFifths: 1, accidental: 0).alter == 0)
        #expect(ScoreEditor.pitch(atY: 2, clef: .treble, keyFifths: -2).alter == -1)
    }

    @Test func aPlaceAcrossTheMeasureSnapsToASixteenth() {
        let editor = ScoreEditor.blank()
        #expect(editor.snappedDivision(fractionAcrossMeasure: 0.26, measure: 0) == 4)
        #expect(editor.snappedDivision(fractionAcrossMeasure: 1.4, measure: 0) == 15)
        #expect(editor.snappedDivision(fractionAcrossMeasure: 0.5, measure: 7) == nil)
    }

    @Test func newMeasuresAndClefChangesApplyToTheScore() {
        var editor = ScoreEditor.blank(measureCount: 2)
        editor.addMeasure()
        #expect(editor.score.measureCount == 3)
        editor.setClef(.bass, staff: 1)
        #expect(editor.score.parts[0].measures.allSatisfy { $0.clefsByStaff[1] == .bass })
    }

    @Test func theGridSnapsToTheSelectedNoteLength() {
        let editor = ScoreEditor.blank()
        #expect(editor.snappedDivision(fractionAcrossMeasure: 0.6, measure: 0, grid: 4) == 8)
        #expect(editor.snappedDivision(fractionAcrossMeasure: 1.4, measure: 0, grid: 4) == 12)
        #expect(editor.snappedDivision(fractionAcrossMeasure: -0.2, measure: 0, grid: 8) == 0)
    }

    // MARK: Pointing at the page

    @Test func aPointOnABlankStaffIsFoundAndConvertedToAMeasureAndHeight() throws {
        let editor = ScoreEditor.blank(isGrandStaff: true, measureCount: 2)
        let layout = ScoreLayoutEngine.layout(score: editor.score)
        let areas = layout.staffAreas
        #expect(areas.count == 4)
        let upper = try #require(areas.first { $0.measureIndex == 1 && $0.staffNumber == 1 })
        let target = try #require(layout.placementTarget(at: CGPoint(x: (upper.leftX + upper.rightX) / 2, y: upper.topY + 1)))
        #expect(target.measureIndex == 1)
        #expect(target.staffNumber == 1)
        #expect(abs(target.yFromTopLine - 1) < 1e-9)
        #expect(abs(target.fractionAcrossMeasure - 0.5) < 1e-9)
    }

    @Test func aPointFarFromAnyStaffFindsNothingAndTheLowerStaffIsChosenNearIt() throws {
        let editor = ScoreEditor.blank(isGrandStaff: true)
        let layout = ScoreLayoutEngine.layout(score: editor.score)
        #expect(layout.placementTarget(at: CGPoint(x: -50, y: 2)) == nil)
        let lower = try #require(layout.staffAreas.first { $0.staffNumber == 2 })
        let target = layout.placementTarget(at: CGPoint(x: lower.leftX + 1, y: lower.topY + 2))
        #expect(target?.staffNumber == 2)
    }
}

struct WritablePieceTests {
    @Test func aPieceSurvivesBeingCarriedAsText() {
        for piece in [WritablePiece.note(.quarter, dots: 1), .rest(.eighth, dots: 0), .note(.whole, dots: 0)] {
            #expect(WritablePiece(payload: piece.payload) == piece)
        }
    }

    @Test func nonsenseTextIsNotAPiece() {
        #expect(WritablePiece(payload: "note:quarter") == nil)
        #expect(WritablePiece(payload: "chord:quarter:0") == nil)
        #expect(WritablePiece(payload: "note:breve:0") == nil)
        #expect(WritablePiece(payload: "note:quarter:7") == nil)
        #expect(WritablePiece(payload: "<script>") == nil)
    }
}
