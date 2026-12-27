import Testing
import Foundation
@testable import SakuraAgent

@MainActor
struct ComposeSessionTests {
    private func session(_ instrument: InstrumentChoice = .piano) -> ComposeSession {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("compose-\(UUID().uuidString)", isDirectory: true)
        return ComposeSession(instrument: instrument, store: WrittenScoreStore(directory: folder))
    }

    /// A spot on the first staff: `fraction` across measure `measure`, `y` staff spaces below the top line (E4 is y = 4 in treble).
    private func spot(measure: Int = 0, staff: Int = 1, fraction: Double = 0, y: Double = 4) -> PlacementTarget {
        PlacementTarget(measureIndex: measure, partIndex: 0, staffNumber: staff, yFromTopLine: y, fractionAcrossMeasure: fraction)
    }

    @Test func eachInstrumentStartsWithItsOwnStavesAndGallery() {
        let piano = session(.piano)
        #expect(piano.score.parts[0].staffCount == 2 && piano.score.parts[0].transposeSemitones == 0)
        #expect(piano.galleryCategories.flatMap(\.items).contains { $0.id == "pedal" })
        let clarinet = session(.clarinet)
        #expect(clarinet.score.parts[0].staffCount == 1 && clarinet.score.parts[0].transposeSemitones == -2)
        #expect(!clarinet.galleryCategories.flatMap(\.items).contains { $0.id == "pedal" })
        #expect(clarinet.galleryCategories.flatMap(\.items).contains { $0.id == "articulation.breath" })
        // Anything else counts as piano.
        #expect(session(.auto).instrument == .piano)
    }

    @Test func droppingANoteThenAMarkOnItWorks() throws {
        let compose = session()
        let quarter = try #require(ComposeGallery.item(id: "note.quarter", for: .piano))
        #expect(compose.drop(quarter.payload, at: spot()))
        #expect(compose.hasNotes)
        #expect(compose.selectedNote != nil)
        let staccato = try #require(ComposeGallery.item(id: "articulation.staccato", for: .piano))
        #expect(compose.drop(staccato.payload, at: spot(fraction: 0.05)))
        let note = try #require(compose.score.parts[0].measures[0].notes.first { !$0.isRest })
        #expect(note.articulations == [.staccato])
    }

    @Test func aMarkDroppedOnAnEmptySpotSaysWhy() throws {
        let compose = session()
        let accent = try #require(ComposeGallery.item(id: "articulation.accent", for: .piano))
        #expect(!compose.drop(accent.payload, at: spot()))
        #expect(compose.lastError == .noSuchNote)
        #expect(!compose.editor.canUndo)
        #expect(!compose.drop("mark:no.such.item", at: spot()))
        #expect(!compose.drop("garbage", at: spot()))
    }

    @Test func aNoteThatDoesNotFitIsRefused() throws {
        let compose = session()
        compose.selectedPiece = .note(.whole, dots: 0)
        #expect(compose.place(at: spot(fraction: 0.5)) == nil)
        #expect(compose.lastError == .doesNotFit)
    }

    @Test func theMarksMenuAppliesAndRemovesOnTheSelectedNote() throws {
        let compose = session()
        compose.place(at: spot())
        let dynamicsItem = try #require(ComposeGallery.item(id: "ornament.trill", for: .piano))
        #expect(compose.applyToSelection(dynamicsItem))
        #expect(compose.score.parts[0].measures[0].notes.first { !$0.isRest }?.ornaments == [.trill])
        compose.removeFromSelection(dynamicsItem)
        #expect(compose.score.parts[0].measures[0].notes.first { !$0.isRest }?.ornaments.isEmpty == true)
        compose.selectedNote = nil
        #expect(!compose.applyToSelection(dynamicsItem))
        #expect(compose.lastError == .noSuchNote)
    }

    @Test func aChosenOptionIsUsedForTheNextDrop() throws {
        let compose = session()
        compose.place(at: spot())
        let dynamic = try #require(ComposeGallery.item(id: "dynamic", for: .piano))
        compose.chooseOption("ff", for: dynamic)
        let place = try #require(compose.composeTarget(from: spot(fraction: 0.1)))
        #expect(compose.apply(dynamic, at: place))
        #expect(compose.score.parts[0].measures[0].directions.first?.kind == .dynamic("ff"))
    }

    @Test func aSpanCanBeStretchedByBeatsAndStopsAtTheLimits() throws {
        let compose = session()
        let place = ComposeTarget(measure: 0, staff: 1, division: 0, note: nil)
        let hairpin = try #require(ComposeGallery.item(id: "hairpin.crescendo", for: .piano))
        // A hairpin needs no note under it.
        #expect(compose.apply(hairpin, choice: "8", at: place))
        var span = try #require(compose.spans.first)
        #expect(compose.resize(span, byBeats: 2))
        span = try #require(compose.spans.first)
        #expect(span.end == ScorePosition(measure: 0, division: 15) || span.end == ScorePosition(measure: 1, division: 0))
        #expect(compose.resize(span, byBeats: -2))
        span = try #require(compose.spans.first)
        #expect(span.end == ScorePosition(measure: 0, division: 8))
        #expect(!compose.resize(span, byBeats: -10))
        #expect(compose.lastError != nil)
        compose.remove(span)
        #expect(compose.spans.isEmpty)
    }

    @Test func notesOutsideTheRangeAreMarkedButKept() throws {
        let compose = session(.clarinet)
        compose.selectedPiece = .note(.quarter, dots: 0)
        // y = 20 staff spaces below the top line is far below the clarinet's lowest written note.
        let id = try #require(compose.place(at: spot(y: 20)))
        #expect(compose.outOfRangeNotes == [id])
        #expect(compose.noteHighlights[id] == .selected)
        compose.selectedNote = nil
        #expect(compose.noteHighlights[id] == .missed)
        #expect(compose.score.parts[0].measures[0].notes.contains { !$0.isRest })
    }

    @Test func changingInstrumentStartsANewPieceAndKeepsTheTitle() {
        let compose = session(.piano)
        compose.setTitle("Mine")
        compose.place(at: spot())
        compose.startNewPiece(for: .clarinet)
        #expect(!compose.hasNotes)
        #expect(compose.score.title == "Mine")
        #expect(compose.score.parts[0].transposeSemitones == -2)
    }

    @Test func undoAndRedoStepThroughEdits() throws {
        let compose = session()
        compose.place(at: spot())
        let trill = try #require(ComposeGallery.item(id: "ornament.trill", for: .piano))
        compose.applyToSelection(trill)
        compose.undo()
        #expect(compose.score.parts[0].measures[0].notes.first { !$0.isRest }?.ornaments.isEmpty == true)
        compose.undo()
        #expect(!compose.hasNotes)
        compose.redo()
        #expect(compose.hasNotes)
    }

    @Test func savingKeepsTheWrittenPiece() throws {
        let compose = session()
        compose.place(at: spot())
        #expect(compose.save(named: "Test piece"))
        let url = try #require(compose.savedURL)
        #expect(FileManager.default.fileExists(atPath: url.path))
        #expect(compose.musicXML.contains("<score-partwise"))
    }

    // MARK: MIDI export

    @Test func midiExportReadsBackAsTheSameSoundingNotes() throws {
        let compose = session(.clarinet)
        compose.selectedPiece = .note(.quarter, dots: 0)
        compose.place(at: spot(fraction: 0, y: 4))
        compose.place(at: spot(fraction: 0.25, y: 3))
        compose.place(at: spot(fraction: 0.5, y: 2))
        let parsed = try MIDIFileParser.parse(data: compose.midiData)
        #expect(parsed.ticksPerQuarterNote == 480)
        #expect(parsed.notes.count == 3)
        #expect(parsed.tempoBeatsPerMinute == 100)
        #expect(parsed.beatsPerMeasure == 4 && parsed.beatUnit == 4)
        let expected = compose.score.parts[0].measures[0].notes.filter { !$0.isRest }.compactMap { $0.pitch }
            .map { compose.score.parts[0].soundingMidiNumber(forWritten: $0) }
        #expect(parsed.notes.map(\.midiNumber).sorted() == expected.sorted())
        #expect(parsed.notes.map { $0.endTick - $0.startTick } == [480, 480, 480])
    }

    @Test func midiCarriesTempoKeyAndTimeSignature() throws {
        var editor = ScoreEditor.blank(measureCount: 2)
        editor.place(.note(.half, dots: 0), pitch: MusicPitch(step: .a, octave: 4), measure: 0, staff: 1, startDivision: 0)
        try editor.edit { ComposeEdits.setTempo(72, in: &$0) }.get()
        try editor.edit { ComposeEdits.setTimeSignature(beats: 3, unit: 4, fromMeasure: 0, in: &$0) }.get()
        try editor.edit { ComposeEdits.setKeySignature(fifths: 2, isMinor: false, fromMeasure: 0, in: &$0) }.get()
        let parsed = try MIDIFileParser.parse(data: MIDIFileWriter.data(for: editor.score))
        // MIDI stores microseconds per beat, so the tempo comes back a hair off.
        #expect(abs((parsed.tempoBeatsPerMinute ?? 0) - 72) < 0.01)
        #expect(parsed.beatsPerMeasure == 3 && parsed.beatUnit == 4)
        #expect(parsed.keyFifths == 2)
    }

    @Test func variableLengthNumbersFollowTheMIDIRule() {
        #expect(MIDIFileWriter.variableLength(0) == [0])
        #expect(MIDIFileWriter.variableLength(127) == [0x7F])
        #expect(MIDIFileWriter.variableLength(128) == [0x81, 0x00])
        #expect(MIDIFileWriter.variableLength(480) == [0x83, 0x60])
        #expect(MIDIFileWriter.variableLength(16384) == [0x81, 0x80, 0x00])
    }
}
