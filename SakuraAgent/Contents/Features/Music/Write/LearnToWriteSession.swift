import Foundation

/// Runs Learn to Write: the piece she is writing, the piece she has picked from the palette, the
/// live hint words while she plays, and the check of her last take. Nothing here writes notes for
/// her: every note in the score is one she placed.
@MainActor
@Observable
final class LearnToWriteSession {
    private(set) var editor: ScoreEditor
    var selectedPiece = WritablePiece.note(.quarter, dots: 0)
    /// -1 flat, 0 natural, +1 sharp; nil follows the key signature.
    var accidental: Int?
    var hintLevel = WriteHintLevel.pitchName
    var isCheckEnabled = true
    private(set) var hintText: String?
    private(set) var clefNudge: String?
    private(set) var isRecordingTake = false
    private(set) var checkItems: [WriteCheckItem] = []
    private(set) var lastError: ScoreEditError?
    private(set) var savedURL: URL?

    let listening: MusicListeningSession
    let player = ScorePlayer()
    private var collector: HeardNoteCollector
    private var take: [HeardNote] = []
    private let store: WrittenScoreStore

    init(editor: ScoreEditor = .blank(), listening: MusicListeningSession, store: WrittenScoreStore = WrittenScoreStore()) {
        self.editor = editor
        self.listening = listening
        self.store = store
        collector = HeardNoteCollector(profile: listening.activeProfile)
        listening.onFrame = { [weak self] frame, _ in self?.receive(frame: frame) }
    }

    var score: MusicScore { editor.score }
    var clef: MusicClef { editor.score.parts.first?.measures.first?.clefsByStaff[1] ?? .treble }

    // MARK: Writing

    /// The pitch a point on the staff would give, for the name shown while pointing.
    func pitch(at target: PlacementTarget) -> MusicPitch? {
        guard let measure = editor.score.parts.first?.measures[safe: target.measureIndex] else { return nil }
        let clef = measure.clefsByStaff[target.staffNumber] ?? .treble
        return ScoreEditor.pitch(atY: target.yFromTopLine, clef: clef, keyFifths: measure.keyFifths, accidental: accidental)
    }

    /// The words shown while pointing at a spot ("E♭4"), so she learns the name of what she is about to place.
    func previewName(at target: PlacementTarget) -> String? {
        selectedPiece.isRest ? nil : pitch(at: target)?.displayName
    }

    /// Places the selected piece where she pointed. Returns the new note's id on success.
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
            checkItems = []
            return id
        case .failure(let error):
            lastError = error
            return nil
        }
    }

    func remove(_ id: ScoreNoteID) {
        lastError = nil
        if case .failure(let error) = editor.remove(id) { lastError = error }
        checkItems = []
    }

    func setAccidental(_ alter: Int, for id: ScoreNoteID) {
        if case .failure(let error) = editor.setAccidental(alter, for: id) { lastError = error }
    }

    /// Starts a fresh piece (a different instrument means a different staff layout and transposition).
    func restart(grandStaff: Bool, transposeSemitones: Int) {
        editor = .blank(title: editor.score.title, isGrandStaff: grandStaff, measureCount: max(editor.score.measureCount, 4), transposeSemitones: transposeSemitones)
        checkItems = []
        lastError = nil
    }

    func undo() { editor.undo(); checkItems = [] }
    func redo() { editor.redo(); checkItems = [] }
    func addMeasure() { editor.addMeasure() }
    func setClef(_ clef: MusicClef) { editor.setClef(clef, staff: 1) }

    // MARK: Listening, hints and the check

    private func receive(frame: AnalysisFrame) {
        let note = frame.nearestNote
        hintText = WriteHintModel.hint(
            soundingMidi: frame.rms > 0.01 ? note?.midiNumber : nil, cents: note?.centsOffset ?? 0, level: hintLevel,
            transposition: listening.activeProfile.transposition, clef: clef
        )
        guard isRecordingTake else { return }
        take.append(contentsOf: collector.collect(frame: frame, expected: []))
    }

    /// Starts listening and recording a take: what she plays is compared with what she wrote.
    func startTake() {
        take = []
        checkItems = []
        clefNudge = nil
        collector = HeardNoteCollector(profile: listening.activeProfile)
        collector.referenceA4Hz = listening.referenceA4Hz
        isRecordingTake = true
        listening.start()
    }

    /// Ends the take and, when the check is on, compares it with the score.
    func endTake() {
        isRecordingTake = false
        let transposition = listening.activeProfile.transposition
        clefNudge = WriteHintModel.clefNudge(
            heardWrittenMidis: take.map { transposition.writtenMidiNumber(fromSounding: $0.midi) }, clef: clef
        )
        if isCheckEnabled {
            checkItems = WriteChecker.check(score: editor.score, heardSoundingMidis: take.sorted { $0.time < $1.time }.map(\.midi), transposition: transposition)
        }
    }

    func stopListening() {
        isRecordingTake = false
        listening.stop()
        hintText = nil
    }

    /// Sentences about what differs, in order; empty when everything matches or the check is off.
    var checkSentences: [String] { checkItems.compactMap(WriteChecker.sentence(for:)) }

    /// How each written note is marked after a check: blue when it matched, red when it did not.
    var noteHighlights: [ScoreNoteID: NoteHighlight] {
        var result: [ScoreNoteID: NoteHighlight] = [:]
        for item in checkItems {
            switch item {
            case .match(let id?): result[id] = .hit
            case .differs(_, _, let id?), .notPlayed(_, let id?): result[id] = .missed
            default: break
            }
        }
        return result
    }

    // MARK: Playing and saving

    func play() {
        var timeline = ScorePlaybackBuilder.build(score: editor.score)
        if timeline.tempoChanges.isEmpty { timeline.tempoChanges = [TempoChange(quarter: 0, beatsPerMinute: 100)] }
        player.program = listening.activeProfile.kind == .bFlatClarinet ? 71 : 0
        player.play(timeline: timeline)
    }

    func stopPlaying() { player.stop() }

    @discardableResult
    func save(named name: String) -> Bool {
        do {
            savedURL = try store.save(editor.score, named: name, replacing: true)
            return true
        } catch {
            savedURL = nil
            return false
        }
    }

    func savedPieces() -> [URL] { store.list() }

    func open(_ url: URL) -> Bool {
        guard let loaded = try? store.load(url) else { return false }
        editor = ScoreEditor(score: loaded)
        checkItems = []
        return true
    }
}
