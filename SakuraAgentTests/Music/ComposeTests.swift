import Testing
import Foundation
@testable import SakuraAgent

extension Result where Success == Void, Failure == ScoreEditError {
    /// The reason it was refused, or nil when it worked.
    var error: ScoreEditError? {
        if case .failure(let error) = self { return error }
        return nil
    }
}

struct ComposeTests {
    // MARK: Helpers

    private func quarterNotes(grandStaff: Bool = false, measures: Int = 4) -> ScoreEditor {
        var editor = ScoreEditor.blank(title: "Test", isGrandStaff: grandStaff, measureCount: measures)
        for measure in 0..<measures {
            for beat in 0..<4 {
                editor.place(.note(.quarter, dots: 0), pitch: MusicPitch(step: .c, octave: 4), measure: measure, staff: 1, startDivision: beat * 4)
            }
        }
        return editor
    }

    private func noteID(_ editor: ScoreEditor, measure: Int, division: Int, staff: Int = 1) -> ScoreNoteID? {
        let notes = editor.score.parts[0].measures[measure].notes
        guard let index = notes.firstIndex(where: { $0.startDivision == division && $0.staffNumber == staff && !$0.isRest }) else { return nil }
        return ScoreNoteID(partIndex: 0, measureIndex: measure, noteIndex: index)
    }

    private func target(_ editor: ScoreEditor, measure: Int = 0, division: Int = 0, staff: Int = 1) -> ComposeTarget {
        ComposeTarget(measure: measure, staff: staff, division: division, note: noteID(editor, measure: measure, division: division, staff: staff))
    }

    private func item(_ id: String, _ kind: InstrumentProfile.Kind = .piano) throws -> ComposeGalleryItem {
        try #require(ComposeGallery.item(id: id, for: kind))
    }

    private func note(_ editor: ScoreEditor, measure: Int, division: Int) throws -> MusicNote {
        try #require(editor.score.parts[0].measures[measure].notes.first { $0.startDivision == division && !$0.isRest })
    }

    // MARK: Positions

    @Test func positionsMoveAcrossMeasuresAndStopAtTheEnd() {
        let score = quarterNotes().score
        #expect(ComposeEdits.position(ScorePosition(measure: 0, division: 12), plus: 8, in: score) == ScorePosition(measure: 1, division: 4))
        #expect(ComposeEdits.position(ScorePosition(measure: 3, division: 8), plus: 100, in: score) == ScorePosition(measure: 3, division: 15))
        #expect(ComposeEdits.linear(ScorePosition(measure: 2, division: 4), in: score) == 36)
    }

    @Test func snappingRoundsToTheBeatAndToTheNextMeasureAtTheBarline() {
        let score = quarterNotes().score
        #expect(ComposeEdits.snapped(ScorePosition(measure: 0, division: 5), grid: 4, in: score) == ScorePosition(measure: 0, division: 4))
        #expect(ComposeEdits.snapped(ScorePosition(measure: 0, division: 15), grid: 4, in: score) == ScorePosition(measure: 1, division: 0))
        #expect(ComposeEdits.snapped(ScorePosition(measure: 3, division: 15), grid: 4, in: score) == ScorePosition(measure: 3, division: 15))
    }

    // MARK: Spans

    @Test func aHairpinCanBeAddedFoundResizedAndRemoved() throws {
        var editor = quarterNotes()
        let start = ScorePosition(measure: 0, division: 0)
        try editor.edit { ComposeEdits.addSpan(.hairpin(isCrescendo: true), staff: 1, from: start, to: ScorePosition(measure: 0, division: 8), in: &$0) }.get()
        var span = try #require(ComposeEdits.spans(in: editor.score).first)
        #expect(span.start == start && span.end == ScorePosition(measure: 0, division: 8))

        // Stretched across the barline, snapped to the beat.
        try editor.edit { ComposeEdits.resizeSpan(span, to: ScorePosition(measure: 1, division: 5), in: &$0) }.get()
        span = try #require(ComposeEdits.spans(in: editor.score).first)
        #expect(span.end == ScorePosition(measure: 1, division: 4))

        try editor.edit { ComposeEdits.removeSpan(span, in: &$0) }.get()
        #expect(ComposeEdits.spans(in: editor.score).isEmpty)
        let leftovers = editor.score.parts[0].measures.flatMap(\.directions)
        #expect(leftovers.isEmpty)
    }

    @Test func aSpanCannotEndBeforeItStartsOrOverlapItsOwnKind() throws {
        var editor = quarterNotes()
        let start = ScorePosition(measure: 0, division: 4)
        #expect(editor.edit { ComposeEdits.addSpan(.pedal, staff: 1, from: start, to: start, in: &$0) } .error == .notAFinePlace)
        #expect(editor.edit { ComposeEdits.addSpan(.pedal, staff: 1, from: start, to: ScorePosition(measure: 0, division: 2), in: &$0) } .error == .notAFinePlace)
        try editor.edit { ComposeEdits.addSpan(.pedal, staff: 1, from: start, to: ScorePosition(measure: 1, division: 0), in: &$0) }.get()
        #expect(editor.edit { ComposeEdits.addSpan(.pedal, staff: 1, from: ScorePosition(measure: 0, division: 8), to: ScorePosition(measure: 1, division: 4), in: &$0) } .error == .notAFinePlace)
        // A different kind may overlap.
        #expect(editor.edit { ComposeEdits.addSpan(.hairpin(isCrescendo: false), staff: 1, from: start, to: ScorePosition(measure: 0, division: 12), in: &$0) } .error == nil)
        #expect(editor.edit { ComposeEdits.addSpan(.pedal, staff: 1, from: ScorePosition(measure: 9, division: 0), to: ScorePosition(measure: 9, division: 4), in: &$0) } .error == .noSuchMeasure)
    }

    @Test func resizingKeepsTheEndInsideThePieceAndClearOfTheNextSpan() throws {
        var editor = quarterNotes()
        try editor.edit { ComposeEdits.addSpan(.pedal, staff: 1, from: ScorePosition(measure: 0, division: 0), to: ScorePosition(measure: 0, division: 8), in: &$0) }.get()
        try editor.edit { ComposeEdits.addSpan(.pedal, staff: 1, from: ScorePosition(measure: 1, division: 0), to: ScorePosition(measure: 1, division: 8), in: &$0) }.get()
        let first = try #require(ComposeEdits.spans(in: editor.score).first)
        #expect(editor.edit { ComposeEdits.resizeSpan(first, to: ScorePosition(measure: 0, division: 0), in: &$0) } .error == .notAFinePlace)
        #expect(editor.edit { ComposeEdits.resizeSpan(first, to: ScorePosition(measure: 1, division: 8), in: &$0) } .error == .notAFinePlace)
        #expect(editor.edit { ComposeEdits.resizeSpan(first, to: ScorePosition(measure: 7, division: 0), in: &$0) } .error == .noSuchMeasure)
        #expect(ComposeEdits.spans(in: editor.score).first == first)
    }

    @Test func anOctaveBracketMovesTheNotesUnderItAndOnlyThose() throws {
        var editor = quarterNotes()
        try editor.edit { ComposeEdits.addSpan(.octaveShift(label: "8va", offset: -1), staff: 1, from: ScorePosition(measure: 0, division: 4), to: ScorePosition(measure: 0, division: 12), in: &$0) }.get()
        #expect(try note(editor, measure: 0, division: 0).writtenOctaveOffset == 0)
        #expect(try note(editor, measure: 0, division: 4).writtenOctaveOffset == -1)
        #expect(try note(editor, measure: 0, division: 8).writtenOctaveOffset == -1)
        #expect(try note(editor, measure: 0, division: 12).writtenOctaveOffset == 0)
        let span = try #require(ComposeEdits.spans(in: editor.score).first)
        try editor.edit { ComposeEdits.resizeSpan(span, to: ScorePosition(measure: 0, division: 8), in: &$0) }.get()
        #expect(try note(editor, measure: 0, division: 8).writtenOctaveOffset == 0)
        try editor.edit { ComposeEdits.removeSpan(ComposeEdits.spans(in: $0).first!, in: &$0) }.get()
        #expect(try note(editor, measure: 0, division: 4).writtenOctaveOffset == 0)
    }

    // MARK: Time, key, clef, repeats

    @Test func timeSignaturesChangeTheMeasureLengthAndRefillRests() throws {
        var editor = ScoreEditor.blank(measureCount: 3)
        try editor.edit { ComposeEdits.setTimeSignature(beats: 6, unit: 8, fromMeasure: 1, in: &$0) }.get()
        let measures = editor.score.parts[0].measures
        #expect(measures[0].fullMeasureDivisions == 16)
        #expect(measures[1].fullMeasureDivisions == 12 && measures[2].fullMeasureDivisions == 12)
        #expect(measures[1].notes.map(\.durationDivisions).reduce(0, +) == 12)
        try editor.edit { ComposeEdits.setTimeSignature(beats: 2, unit: 2, symbol: .cut, fromMeasure: 0, in: &$0) }.get()
        #expect(editor.score.parts[0].measures[0].timeSymbol == .cut)
        #expect(ComposeEdits.measureDivisions(beats: 12, unit: 8) == 24)
        #expect(ComposeEdits.measureDivisions(beats: 7, unit: 8) == 14)
        #expect(ComposeEdits.measureDivisions(beats: 4, unit: 3) == nil)
    }

    @Test func aTimeSignatureThatWouldCutANoteOffIsRefusedAndChangesNothing() {
        var editor = ScoreEditor.blank(measureCount: 2)
        editor.place(.note(.whole, dots: 0), pitch: MusicPitch(step: .c, octave: 4), measure: 1, staff: 1, startDivision: 0)
        let before = editor.score
        #expect(editor.edit { ComposeEdits.setTimeSignature(beats: 3, unit: 4, fromMeasure: 0, in: &$0) } .error == .doesNotFit)
        #expect(editor.score == before)
        #expect(!ComposeEdits.canChangeTimeSignature(beats: 3, unit: 4, fromMeasure: 0, in: before))
        #expect(ComposeEdits.canChangeTimeSignature(beats: 3, unit: 4, fromMeasure: 0, in: ScoreEditor.blank().score))
    }

    @Test func keyAndClefChangeFromAMeasureOn() throws {
        var editor = ScoreEditor.blank(measureCount: 4)
        try editor.edit { ComposeEdits.setKeySignature(fifths: -3, isMinor: true, fromMeasure: 2, in: &$0) }.get()
        try editor.edit { ComposeEdits.setClef(.bass, staff: 1, fromMeasure: 1, in: &$0) }.get()
        let measures = editor.score.parts[0].measures
        #expect(measures[1].keyFifths == 0 && measures[2].keyFifths == -3 && measures[3].keyIsMinor)
        #expect(measures[0].clefsByStaff[1] == .treble && measures[3].clefsByStaff[1] == .bass)
        #expect(editor.edit { ComposeEdits.setKeySignature(fifths: 9, isMinor: false, fromMeasure: 0, in: &$0) } .error == .notAFinePlace)
    }

    @Test func repeatsEndingsAndBarlines() throws {
        var editor = ScoreEditor.blank(measureCount: 4)
        try editor.edit { ComposeEdits.setRepeatStart(true, measure: 0, in: &$0) }.get()
        try editor.edit { ComposeEdits.setRepeatEnd(true, playCount: 3, measure: 1, in: &$0) }.get()
        try editor.edit { ComposeEdits.setEnding([1], measure: 1, in: &$0) }.get()
        try editor.edit { ComposeEdits.setBarStyle(.final, measure: 3, in: &$0) }.get()
        let measures = editor.score.parts[0].measures
        #expect(measures[0].startsRepeat && measures[1].endsRepeat && measures[1].repeatPlayCount == 3)
        #expect(measures[1].endingNumbers == [1] && measures[3].endBarStyle == .final)
        #expect(editor.edit { ComposeEdits.setRepeatEnd(true, playCount: 1, measure: 1, in: &$0) } .error == .noSuchMeasure)
        #expect(editor.edit { ComposeEdits.setBarStyle(.double, measure: 8, in: &$0) } .error == .noSuchMeasure)
    }

    // MARK: Marks on notes

    @Test func articulationsToggleAndOrnamentsReplaceEachOther() throws {
        var editor = quarterNotes()
        let id = try #require(noteID(editor, measure: 0, division: 0))
        try editor.edit { ComposeEdits.setArticulation(.staccato, on: true, for: id, in: &$0) }.get()
        try editor.edit { ComposeEdits.setArticulation(.accent, on: true, for: id, in: &$0) }.get()
        #expect(try note(editor, measure: 0, division: 0).articulations == [.staccato, .accent])
        try editor.edit { ComposeEdits.setArticulation(.staccato, on: false, for: id, in: &$0) }.get()
        #expect(try note(editor, measure: 0, division: 0).articulations == [.accent])
        try editor.edit { ComposeEdits.setOrnament(.trill, for: id, in: &$0) }.get()
        try editor.edit { ComposeEdits.setOrnament(.turn, for: id, in: &$0) }.get()
        #expect(try note(editor, measure: 0, division: 0).ornaments == [.turn])
    }

    @Test func marksCannotGoOnRestsOrMissingNotes() {
        var editor = ScoreEditor.blank(measureCount: 1)
        let rest = ScoreNoteID(partIndex: 0, measureIndex: 0, noteIndex: 0)
        #expect(editor.edit { ComposeEdits.setArticulation(.staccato, on: true, for: rest, in: &$0) } .error == .noSuchNote)
        #expect(editor.edit { ComposeEdits.setOrnament(.trill, for: ScoreNoteID(partIndex: 0, measureIndex: 5, noteIndex: 0), in: &$0) } .error == .noSuchNote)
        #expect(!editor.canUndo)
    }

    @Test func aTieNeedsTheSamePitchNext() throws {
        var editor = quarterNotes()
        // Replace the third note with a D (a note placed on a same-length note would join it as a chord).
        editor.remove(ScoreNoteID(partIndex: 0, measureIndex: 0, noteIndex: try #require(noteID(editor, measure: 0, division: 8)).noteIndex))
        editor.place(.note(.quarter, dots: 0), pitch: MusicPitch(step: .d, octave: 4), measure: 0, staff: 1, startDivision: 8)
        let first = try #require(noteID(editor, measure: 0, division: 0))
        try editor.edit { ComposeEdits.setTie(true, for: first, in: &$0) }.get()
        let tiedFrom = try note(editor, measure: 0, division: 0)
        let tiedTo = try note(editor, measure: 0, division: 4)
        #expect(tiedFrom.tiesToNext && tiedTo.tiedFromPrevious)
        let second = try #require(noteID(editor, measure: 0, division: 4))
        #expect(editor.edit { ComposeEdits.setTie(true, for: second, in: &$0) } .error == .notAFinePlace)
        // Across the barline.
        let last = try #require(noteID(editor, measure: 0, division: 12))
        try editor.edit { ComposeEdits.setTie(true, for: last, in: &$0) }.get()
        #expect(try note(editor, measure: 1, division: 0).tiedFromPrevious)
        try editor.edit { ComposeEdits.setTie(false, for: first, in: &$0) }.get()
        #expect(try !note(editor, measure: 0, division: 0).tiesToNext)
    }

    @Test func aSlurCoversTheRequestedNumberOfNotesAndCanBeRemoved() throws {
        var editor = quarterNotes()
        let first = try #require(noteID(editor, measure: 0, division: 8))
        try editor.edit { ComposeEdits.addSlur(noteCount: 4, from: first, in: &$0) }.get()
        #expect(try note(editor, measure: 0, division: 8).slurStartCount == 1)
        #expect(try note(editor, measure: 1, division: 4).slurStopCount == 1)
        try editor.edit { ComposeEdits.removeSlurs(startingAt: first, in: &$0) }.get()
        #expect(try note(editor, measure: 0, division: 8).slurStartCount == 0)
        #expect(try note(editor, measure: 1, division: 4).slurStopCount == 0)
        let near = try #require(noteID(editor, measure: 3, division: 8))
        #expect(editor.edit { ComposeEdits.addSlur(noteCount: 6, from: near, in: &$0) } .error == .notAFinePlace)
    }

    @Test func glissandoLinksTwoNotes() throws {
        var editor = quarterNotes()
        let first = try #require(noteID(editor, measure: 0, division: 0))
        try editor.edit { ComposeEdits.setGlissando(true, for: first, in: &$0) }.get()
        let from = try note(editor, measure: 0, division: 0)
        let to = try note(editor, measure: 0, division: 4)
        #expect(from.glissandoStarts && to.glissandoStops)
    }

    @Test func dynamicsReplaceAtTheSamePlaceAndRefuseUnknownLevels() throws {
        var editor = quarterNotes()
        let place = ScorePosition(measure: 0, division: 4)
        try editor.edit { ComposeEdits.setDynamic("p", at: place, staff: 1, in: &$0) }.get()
        try editor.edit { ComposeEdits.setDynamic("ff", at: place, staff: 1, in: &$0) }.get()
        #expect(editor.score.parts[0].measures[0].directions == [MusicDirection(startDivision: 4, staffNumber: 1, kind: .dynamic("ff"))])
        #expect(editor.edit { ComposeEdits.setDynamic("loud", at: place, staff: 1, in: &$0) } .error == .notAFinePlace)
        try editor.edit { ComposeEdits.setDynamic(nil, at: place, staff: 1, in: &$0) }.get()
        #expect(editor.score.parts[0].measures[0].directions.isEmpty)
    }

    @Test func aRefusedEditLeavesNoUndoStepAndAGoodOneIsOneStep() throws {
        var editor = quarterNotes()
        editor.undo(); editor.undo(); editor.undo()
        let before = editor.score
        let canUndoBefore = editor.canUndo
        _ = editor.edit { ComposeEdits.setTempo(1000, in: &$0) }
        #expect(editor.score == before)
        try editor.edit { ComposeEdits.setTempo(88, in: &$0) }.get()
        #expect(editor.score.initialTempoBeatsPerMinute == 88)
        editor.undo()
        #expect(editor.score == before)
        #expect(editor.canUndo == canUndoBefore)
    }

    // MARK: Gallery

    @Test func eachInstrumentSeesItsOwnItems() {
        let piano = Set(ComposeGallery.items(for: .piano).map(\.id))
        let clarinet = Set(ComposeGallery.items(for: .bFlatClarinet).map(\.id))
        #expect(piano.contains("pedal") && piano.contains("octave.8va") && piano.contains("arpeggio") && piano.contains("fingering"))
        #expect(!clarinet.contains("pedal") && !clarinet.contains("octave.8va") && !clarinet.contains("arpeggio"))
        #expect(clarinet.contains("articulation.breath") && clarinet.contains("glissando") && clarinet.contains("flutter"))
        #expect(!piano.contains("articulation.breath") && !piano.contains("flutter"))
        for shared in ["dynamic", "articulation.staccato", "tie", "slur", "timeSignature", "keySignature", "repeat.start", "ornament.trill", "note.quarter", "rest.half"] {
            #expect(piano.contains(shared) && clarinet.contains(shared), "\(shared)")
        }
    }

    @Test func galleryIDsAreUniqueAndEveryOptionHasItsDefault() {
        let items = ComposeGallery.allItems
        #expect(Set(items.map(\.id)).count == items.count)
        for item in items {
            if let options = item.options {
                #expect(options.choices.contains { $0.id == options.defaultChoiceID }, "\(item.id)")
                #expect(Set(options.choices.map(\.id)).count == options.choices.count, "\(item.id)")
            }
        }
        #expect(ComposeGallery.categories(for: .piano).map(\.category).contains(.instrumentSpecific))
    }

    @Test func noteAndRestItemsCarryTheStaffWritingPayload() throws {
        let quarter = try item("note.quarter")
        #expect(WritablePiece(payload: quarter.payload) == .note(.quarter, dots: 0))
        #expect(ComposeGallery.markID(fromPayload: quarter.payload) == nil)
        let dotted = try item("note.half.dotted")
        #expect(WritablePiece(payload: dotted.payload) == .note(.half, dots: 1))
        let staccato = try item("articulation.staccato")
        #expect(ComposeGallery.markID(fromPayload: staccato.payload) == "articulation.staccato")
    }

    @Test func everyItemAppliesWithItsDefaultOrRefusesCleanly() throws {
        for kind in [InstrumentProfile.Kind.piano, .bFlatClarinet] {
            for gallery in ComposeGallery.items(for: kind) where gallery.target != .staffSpot {
                var editor = quarterNotes(grandStaff: kind == .piano)
                let result = ComposeGallery.apply(gallery, at: target(editor, measure: 0, division: 0), in: &editor)
                // A time signature may be refused when a note would be cut off; everything else applies.
                let allowed: ScoreEditError? = gallery.id == "timeSignature" ? .doesNotFit : nil
                #expect(result.error == nil || result.error == allowed, "\(gallery.id) on \(kind)")
                // Removing is also safe, whether or not there was anything to remove.
                var cleanup = editor
                _ = ComposeGallery.remove(gallery, at: target(cleanup, measure: 0, division: 0), in: &cleanup)
            }
        }
    }

    @Test func droppingUsesTheDefaultAndRemovingTakesTheMarkOff() throws {
        var editor = quarterNotes()
        let place = target(editor, measure: 0, division: 4)
        try ComposeGallery.apply(item("dynamic"), at: place, in: &editor).get()
        #expect(editor.score.parts[0].measures[0].directions.first?.kind == .dynamic("mf"))
        try ComposeGallery.apply(item("dynamic"), choice: "pp", at: place, in: &editor).get()
        #expect(editor.score.parts[0].measures[0].directions.first?.kind == .dynamic("pp"))
        try ComposeGallery.remove(item("dynamic"), at: place, in: &editor).get()
        #expect(editor.score.parts[0].measures[0].directions.isEmpty)

        try ComposeGallery.apply(item("hairpin.crescendo"), at: place, in: &editor).get()
        let span = try #require(ComposeEdits.spans(in: editor.score).first)
        #expect(span.start == place.position)
        #expect(ComposeGallery.span(for: "hairpin.crescendo", at: place, in: editor.score) == span)
        #expect(ComposeGallery.span(for: "hairpin.diminuendo", at: place, in: editor.score) == nil)
        try ComposeGallery.remove(item("hairpin.crescendo"), at: place, in: &editor).get()
        #expect(ComposeEdits.spans(in: editor.score).isEmpty)
    }

    @Test func aMarkOnAnEmptySpotIsRefused() throws {
        var editor = ScoreEditor.blank(measureCount: 1)
        let empty = ComposeTarget(measure: 0, staff: 1, division: 0, note: nil)
        let accent = try item("articulation.accent")
        #expect(ComposeGallery.apply(accent, at: empty, in: &editor).error == .noSuchNote)
        #expect(!editor.canUndo)
    }

    @Test func optionMenusOnlyOfferChoicesThatAreValid() throws {
        var editor = ScoreEditor.blank(measureCount: 2)
        editor.place(.note(.whole, dots: 0), pitch: MusicPitch(step: .c, octave: 4), measure: 1, staff: 1, startDivision: 0)
        let timeItem = try item("timeSignature")
        let atFirst = ComposeGallery.validChoices(for: timeItem, at: target(editor, measure: 0), in: editor.score).map(\.id)
        #expect(!atFirst.contains("3/4") && !atFirst.contains("2/4") && atFirst.contains("4/4") && atFirst.contains("5/4") && atFirst.contains("12/8"))
        let atSecond = ComposeGallery.validChoices(for: timeItem, at: target(editor, measure: 1), in: editor.score).map(\.id)
        #expect(!atSecond.contains("3/4"))

        let quarters = quarterNotes()
        let slur = try item("slur")
        let slurChoices = ComposeGallery.validChoices(for: slur, at: target(quarters, measure: 3, division: 8), in: quarters.score).map(\.id)
        #expect(slurChoices == ["2"])
        let noNote = ComposeTarget(measure: 0, staff: 1, division: 0, note: nil)
        #expect(ComposeGallery.validChoices(for: slur, at: noNote, in: quarters.score).isEmpty)
        let accent = try item("articulation.accent")
        #expect(ComposeGallery.validChoices(for: accent, at: target(quarters), in: quarters.score).isEmpty)
        #expect(ComposeGallery.timeSignature(from: "cut")?.symbol == .cut)
        #expect(ComposeGallery.timeSignature(from: "junk") == nil)
    }

    // MARK: Range

    @Test func notesBeyondTheClarinetsRangeAreFlaggedNotMoved() {
        var editor = ScoreEditor.blank(measureCount: 1, transposeSemitones: -2)
        // Written E3 sounds D3, the lowest note; written D3 sounds C3, below the range.
        editor.place(.note(.quarter, dots: 0), pitch: MusicPitch(step: .e, octave: 3), measure: 0, staff: 1, startDivision: 0)
        editor.place(.note(.quarter, dots: 0), pitch: MusicPitch(step: .d, octave: 3), measure: 0, staff: 1, startDivision: 4)
        editor.place(.note(.quarter, dots: 0), pitch: MusicPitch(step: .c, octave: 8), measure: 0, staff: 1, startDivision: 8)
        let flagged = ComposeRangeChecker.outOfRange(in: editor.score, profile: .bFlatClarinet)
        let starts = flagged.map { editor.score.parts[0].measures[$0.measureIndex].notes[$0.noteIndex].startDivision }
        #expect(starts == [4, 8])
        #expect(ComposeRangeChecker.outOfRange(in: editor.score, profile: .piano).isEmpty)
    }

    // MARK: MusicXML round trip

    private func roundTrip(_ score: MusicScore) async throws -> MusicScore {
        let xml = MusicXMLWriter.xml(for: score)
        return try await ScoreImporter().importScore(data: Data(xml.utf8), fileExtension: "musicxml", fallbackTitle: "x")
    }

    @Test func aComposedPieceSurvivesWritingAndReading() async throws {
        var editor = quarterNotes(grandStaff: true)
        editor.place(.note(.half, dots: 0), pitch: MusicPitch(step: .c, octave: 3), measure: 0, staff: 2, startDivision: 0)
        try ComposeGallery.apply(item("timeSignature"), choice: "4/4", at: target(editor, measure: 0), in: &editor).get()
        try ComposeGallery.apply(item("keySignature"), choice: "m-3", at: target(editor, measure: 0), in: &editor).get()
        try ComposeGallery.apply(item("dynamic"), choice: "p", at: target(editor, measure: 0, division: 0), in: &editor).get()
        try ComposeGallery.apply(item("hairpin.crescendo"), choice: "8", at: target(editor, measure: 0, division: 4), in: &editor).get()
        // A span that ends in the middle of a note.
        let hairpin = try #require(ComposeEdits.spans(in: editor.score).first)
        try editor.edit { ComposeEdits.resizeSpan(hairpin, to: ScorePosition(measure: 0, division: 14), grid: 1, in: &$0) }.get()
        try ComposeGallery.apply(item("pedal"), choice: "16", at: target(editor, measure: 1, division: 0), in: &editor).get()
        try ComposeGallery.apply(item("articulation.staccato"), at: target(editor, measure: 0, division: 8), in: &editor).get()
        try ComposeGallery.apply(item("ornament.trill"), at: target(editor, measure: 1, division: 4), in: &editor).get()
        try ComposeGallery.apply(item("ornament.fermata"), at: target(editor, measure: 1, division: 8), in: &editor).get()
        try ComposeGallery.apply(item("slur"), choice: "3", at: target(editor, measure: 2, division: 0), in: &editor).get()
        try ComposeGallery.apply(item("tie"), at: target(editor, measure: 2, division: 12), in: &editor).get()
        try ComposeGallery.apply(item("fingering"), choice: "3", at: target(editor, measure: 3, division: 0), in: &editor).get()
        try ComposeGallery.apply(item("arpeggio"), at: target(editor, measure: 3, division: 4), in: &editor).get()
        try ComposeGallery.apply(item("tremolo"), choice: "2", at: target(editor, measure: 3, division: 8), in: &editor).get()
        try ComposeGallery.apply(item("repeat.start"), at: target(editor, measure: 0), in: &editor).get()
        try ComposeGallery.apply(item("repeat.end"), choice: "3", at: target(editor, measure: 2), in: &editor).get()
        try ComposeGallery.apply(item("ending"), choice: "1", at: target(editor, measure: 2), in: &editor).get()
        try ComposeGallery.apply(item("ending"), choice: "2", at: target(editor, measure: 3), in: &editor).get()
        try ComposeGallery.apply(item("barline"), choice: "final", at: target(editor, measure: 3), in: &editor).get()
        try ComposeGallery.apply(item("words"), choice: "dolce", at: target(editor, measure: 0, division: 8), in: &editor).get()
        try ComposeGallery.apply(item("tempo"), choice: "88", at: target(editor, measure: 0), in: &editor).get()

        let original = editor.score
        let parsed = try await roundTrip(original)
        #expect(parsed.initialTempoBeatsPerMinute == 88)
        #expect(parsed.parts[0].staffCount == 2)
        #expect(parsed.parts[0].measures.count == original.parts[0].measures.count)
        #expect(ComposeEdits.spans(in: parsed) == ComposeEdits.spans(in: original))

        for (index, expected) in original.parts[0].measures.enumerated() {
            let actual = parsed.parts[0].measures[index]
            #expect(actual.keyFifths == expected.keyFifths && actual.keyIsMinor == expected.keyIsMinor, "key \(index)")
            #expect(actual.beatsPerMeasure == expected.beatsPerMeasure && actual.beatUnit == expected.beatUnit, "time \(index)")
            #expect(actual.startsRepeat == expected.startsRepeat && actual.endsRepeat == expected.endsRepeat, "repeat \(index)")
            #expect(actual.endingNumbers == expected.endingNumbers, "ending \(index)")
            #expect(actual.endBarStyle == expected.endBarStyle, "barline \(index)")
            if expected.endsRepeat { #expect(actual.repeatPlayCount == expected.repeatPlayCount) }
            let key: (MusicDirection) -> String = { "\($0.staffNumber):\($0.startDivision):\($0.kind)" }
            #expect(actual.directions.map(key).sorted() == expected.directions.map(key).sorted(), "directions \(index)")
            let sounding: (MusicMeasure) -> [MusicNote] = { $0.notes.filter { !$0.isRest } }
            #expect(sounding(actual).count == sounding(expected).count, "notes \(index)")
            for (got, want) in zip(sounding(actual), sounding(expected)) {
                #expect(got.pitch == want.pitch && got.startDivision == want.startDivision && got.durationDivisions == want.durationDivisions)
                #expect(got.articulations == want.articulations && got.ornaments == want.ornaments)
                #expect(got.slurStartCount == want.slurStartCount && got.slurStopCount == want.slurStopCount)
                #expect(got.tiesToNext == want.tiesToNext && got.tiedFromPrevious == want.tiedFromPrevious)
                #expect(got.fingering == want.fingering && got.isArpeggiated == want.isArpeggiated && got.tremoloSlashes == want.tremoloSlashes)
            }
        }
    }

    @Test func anOctaveBracketAndACutTimePieceSurviveWritingAndReading() async throws {
        var editor = quarterNotes()
        try ComposeGallery.apply(item("octave.8va"), choice: "8", at: target(editor, measure: 0, division: 4), in: &editor).get()
        try ComposeGallery.apply(item("timeSignature"), choice: "cut", at: target(editor, measure: 0), in: &editor).get()
        let parsed = try await roundTrip(editor.score)
        #expect(parsed.parts[0].measures[0].timeSymbol == .cut)
        #expect(ComposeEdits.spans(in: parsed) == ComposeEdits.spans(in: editor.score))
        let offsets = parsed.parts[0].measures[0].notes.filter { !$0.isRest }.map(\.writtenOctaveOffset)
        let expected = editor.score.parts[0].measures[0].notes.filter { !$0.isRest }.map(\.writtenOctaveOffset)
        #expect(offsets == expected)
    }

    @Test func aClarinetPieceKeepsItsTranspositionAndGlissando() async throws {
        var editor = ScoreEditor.blank(title: "Line", measureCount: 2, transposeSemitones: -2)
        editor.place(.note(.quarter, dots: 0), pitch: MusicPitch(step: .g, octave: 4), measure: 0, staff: 1, startDivision: 0)
        editor.place(.note(.quarter, dots: 0), pitch: MusicPitch(step: .a, octave: 4), measure: 0, staff: 1, startDivision: 4)
        try ComposeGallery.apply(item("glissando", .bFlatClarinet), at: target(editor, measure: 0, division: 0), in: &editor).get()
        try ComposeGallery.apply(item("articulation.breath", .bFlatClarinet), at: target(editor, measure: 0, division: 4), in: &editor).get()
        let parsed = try await roundTrip(editor.score)
        #expect(parsed.parts[0].transposeSemitones == -2)
        let notes = parsed.parts[0].measures[0].notes.filter { !$0.isRest }
        #expect(notes[0].glissandoStarts && notes[1].glissandoStops)
        #expect(notes[1].articulations == [.breathMark])
    }
}
