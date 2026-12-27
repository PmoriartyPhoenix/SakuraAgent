import Foundation
import Observation

/// Compose: she writes her own piece by dragging from the gallery. Notes and rests are put on the staff, marks go on notes
/// and places, every change can be undone, and nothing here writes notes for her. All edits go through `ScoreEditor`.
@MainActor
@Observable
final class ComposeSession {
    private(set) var editor: ScoreEditor
    private(set) var instrument = InstrumentChoice.piano
    /// The note picked by tapping it, for the marks menu.
    var selectedNote: ScoreNoteID?
    var selectedPiece = WritablePiece.note(.quarter, dots: 0)
    /// -1 flat, 0 natural, +1 sharp; nil follows the key signature.
    var accidental: Int?
    private(set) var lastError: ScoreEditError?
    private(set) var savedURL: URL?
    /// The choice picked from an item's option menu, used the next time that item is dropped.
    private(set) var chosenOptions: [String: String] = [:]
    let player = ScorePlayer()

    private let store: WrittenScoreStore

    init(instrument: InstrumentChoice = .piano, store: WrittenScoreStore = WrittenScoreStore()) {
        self.store = store
        let kind: InstrumentChoice = instrument == .clarinet ? .clarinet : .piano
        self.instrument = kind
        editor = Self.blank(for: kind, title: "")
    }

    private static func blank(for instrument: InstrumentChoice, title: String, measureCount: Int = 8) -> ScoreEditor {
        instrument == .clarinet
            ? .blank(title: title, measureCount: measureCount, transposeSemitones: -2)
            : .blank(title: title, isGrandStaff: true, measureCount: measureCount)
    }

    var score: MusicScore { editor.score }
    var profile: InstrumentProfile { instrument == .clarinet ? .bFlatClarinet : .piano }
    var galleryCategories: [(category: ComposeCategory, items: [ComposeGalleryItem])] { ComposeGallery.categories(for: profile.kind) }
    var hasNotes: Bool { score.parts[0].measures.contains { $0.notes.contains { !$0.isRest } } }
    var outOfRangeNotes: [ScoreNoteID] { ComposeRangeChecker.outOfRange(in: score, profile: profile) }
    var spans: [ComposeSpan] { ComposeEdits.spans(in: score) }

    /// How each note is marked: the selected one, and notes outside the instrument's range in red (never moved).
    var noteHighlights: [ScoreNoteID: NoteHighlight] {
        var result: [ScoreNoteID: NoteHighlight] = [:]
        for id in outOfRangeNotes { result[id] = .missed }
        if let selectedNote { result[selectedNote] = .selected }
        return result
    }

    /// A new blank piece for an instrument (the staves and the transposition differ), keeping the title.
    func startNewPiece(for newInstrument: InstrumentChoice) {
        instrument = newInstrument == .clarinet ? .clarinet : .piano
        editor = Self.blank(for: instrument, title: editor.score.title)
        selectedNote = nil
        lastError = nil
        savedURL = nil
    }

    func setTitle(_ title: String) { editor.edit { $0.title = title; return .success(()) } }

    // MARK: Targets

    /// The pitch a point on the staff would give.
    func pitch(at target: PlacementTarget) -> MusicPitch? {
        guard let measure = score.parts.first?.measures[safe: target.measureIndex] else { return nil }
        let clef = measure.clefsByStaff[target.staffNumber] ?? .treble
        return ScoreEditor.pitch(atY: target.yFromTopLine, clef: clef, keyFifths: measure.keyFifths, accidental: accidental)
    }

    func previewName(at target: PlacementTarget) -> String? {
        selectedPiece.isRest ? nil : pitch(at: target)?.displayName
    }

    /// The place a gallery item would go: the note sounding there (if any) and its start, so a mark lands on a note.
    func composeTarget(from target: PlacementTarget) -> ComposeTarget? {
        guard let measure = score.parts.first?.measures[safe: target.measureIndex] else { return nil }
        let length = measure.fullMeasureDivisions
        let division = min(max(Int((target.fractionAcrossMeasure * Double(length)).rounded(.down)), 0), max(length - 1, 0))
        let notes = measure.notes
        if let index = notes.firstIndex(where: {
            $0.staffNumber == target.staffNumber && !$0.isRest && !$0.isChordMember && $0.startDivision <= division && division < $0.startDivision + $0.durationDivisions
        }) {
            return ComposeTarget(measure: target.measureIndex, staff: target.staffNumber, division: notes[index].startDivision,
                                 note: ScoreNoteID(partIndex: 0, measureIndex: target.measureIndex, noteIndex: index))
        }
        return ComposeTarget(measure: target.measureIndex, staff: target.staffNumber, division: division, note: nil)
    }

    private func composeTarget(for id: ScoreNoteID) -> ComposeTarget? {
        guard let note = score.parts.first?.measures[safe: id.measureIndex]?.notes[safe: id.noteIndex] else { return nil }
        return ComposeTarget(measure: id.measureIndex, staff: note.staffNumber, division: note.startDivision, note: id)
    }

    // MARK: Writing

    /// Puts the selected note or rest where she pointed.
    @discardableResult
    func place(at target: PlacementTarget) -> ScoreNoteID? {
        lastError = nil
        let grid = min(selectedPiece.durationDivisions ?? 1, 4)
        guard let division = editor.snappedDivision(fractionAcrossMeasure: target.fractionAcrossMeasure, measure: target.measureIndex, grid: grid) else {
            lastError = .noSuchMeasure
            return nil
        }
        switch editor.place(selectedPiece, pitch: pitch(at: target), measure: target.measureIndex, staff: target.staffNumber, startDivision: division) {
        case .success(let id):
            selectedNote = id
            return id
        case .failure(let error):
            lastError = error
            return nil
        }
    }

    /// Handles something dropped on the staff: a note or rest from the gallery is placed, a mark is attached.
    func drop(_ payload: String, at target: PlacementTarget) -> Bool {
        lastError = nil
        if let markID = ComposeGallery.markID(fromPayload: payload) {
            guard let item = ComposeGallery.item(id: markID, for: profile.kind), let place = composeTarget(from: target) else {
                lastError = .noSuchNote
                return false
            }
            return apply(item, at: place)
        }
        guard let piece = WritablePiece(payload: payload) else { return false }
        selectedPiece = piece
        return place(at: target) != nil
    }

    /// Applies an item with the choice made for it (or its default) at a place.
    @discardableResult
    func apply(_ item: ComposeGalleryItem, choice: String? = nil, at target: ComposeTarget) -> Bool {
        lastError = nil
        if let choice { chosenOptions[item.id] = choice }
        switch ComposeGallery.apply(item, choice: choice ?? chosenOptions[item.id], at: target, in: &editor) {
        case .success: return true
        case .failure(let error):
            lastError = error
            return false
        }
    }

    /// Applies an item to the selected note (the marks menu).
    @discardableResult
    func applyToSelection(_ item: ComposeGalleryItem, choice: String? = nil) -> Bool {
        guard let selectedNote, let target = composeTarget(for: selectedNote) else {
            lastError = .noSuchNote
            return false
        }
        return apply(item, choice: choice, at: target)
    }

    func removeFromSelection(_ item: ComposeGalleryItem) {
        lastError = nil
        guard let selectedNote, let target = composeTarget(for: selectedNote) else { lastError = .noSuchNote; return }
        if case .failure(let error) = ComposeGallery.remove(item, at: target, in: &editor) { lastError = error }
    }

    /// The choices the marks menu offers for an item on the selected note, filtered to the valid ones.
    func choices(for item: ComposeGalleryItem) -> [NotationChoice] {
        guard let selectedNote, let target = composeTarget(for: selectedNote) else { return item.options?.choices ?? [] }
        return ComposeGallery.validChoices(for: item, at: target, in: score)
    }

    func chooseOption(_ choice: String, for item: ComposeGalleryItem) { chosenOptions[item.id] = choice }

    /// Takes the selected note off the staff (a rest is left in its place).
    func removeSelectedNote() {
        guard let selectedNote else { return }
        lastError = nil
        if case .failure(let error) = editor.remove(selectedNote) { lastError = error }
        self.selectedNote = nil
    }

    // MARK: Spans

    /// Moves a span's end by whole beats (the keyboard and VoiceOver way to stretch or shrink it).
    @discardableResult
    func resize(_ span: ComposeSpan, byBeats beats: Int) -> Bool {
        lastError = nil
        let newEnd = ComposeEdits.position(span.end, plus: beats * ScoreEditor.divisionsPerQuarter, in: score)
        let result = editor.edit { ComposeEdits.resizeSpan(span, to: newEnd, in: &$0) }
        if case .failure(let error) = result {
            lastError = error
            return false
        }
        return true
    }

    func remove(_ span: ComposeSpan) {
        lastError = nil
        if case .failure(let error) = editor.edit({ ComposeEdits.removeSpan(span, in: &$0) }) { lastError = error }
    }

    // MARK: Piece

    func undo() { editor.undo() }
    func redo() { editor.redo() }
    func addMeasure() { editor.addMeasure() }

    // MARK: Hear and keep

    func play() {
        var timeline = ScorePlaybackBuilder.build(score: score)
        if timeline.tempoChanges.isEmpty { timeline.tempoChanges = [TempoChange(quarter: 0, beatsPerMinute: score.initialTempoBeatsPerMinute ?? 100)] }
        player.program = instrument == .clarinet ? 71 : 0
        player.play(timeline: timeline)
    }

    func stopPlaying() { player.stop() }

    @discardableResult
    func save(named name: String) -> Bool {
        do {
            savedURL = try store.save(score, named: name, replacing: true)
            return true
        } catch {
            savedURL = nil
            return false
        }
    }

    /// The piece as MusicXML text, for exporting.
    var musicXML: String { MusicXMLWriter.xml(for: score) }

    /// The piece as a MIDI file, for exporting.
    var midiData: Data { MIDIFileWriter.data(for: score, program: instrument == .clarinet ? 71 : 0) }
}
