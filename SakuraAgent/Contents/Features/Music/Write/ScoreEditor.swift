import Foundation

/// What can be dragged from the palette onto the staff.
nonisolated enum WritablePiece: Equatable, Sendable {
    case note(MusicNoteType, dots: Int)
    case rest(MusicNoteType, dots: Int)

    var noteType: MusicNoteType {
        switch self {
        case .note(let type, _), .rest(let type, _): return type
        }
    }

    var dots: Int {
        switch self {
        case .note(_, let dots), .rest(_, let dots): return dots
        }
    }

    var isRest: Bool {
        if case .rest = self { return true }
        return false
    }

    /// Text carried by a drag from the palette, such as "note:quarter:1" (a dotted quarter note).
    var payload: String { "\(isRest ? "rest" : "note"):\(noteType.rawValue):\(dots)" }

    init?(payload: String) {
        let parts = payload.split(separator: ":").map(String.init)
        guard parts.count == 3, let type = MusicNoteType(rawValue: parts[1]), let dots = Int(parts[2]), (0...2).contains(dots),
              ScoreEditor.divisions(for: type) != nil else { return nil }
        switch parts[0] {
        case "note": self = .note(type, dots: dots)
        case "rest": self = .rest(type, dots: dots)
        default: return nil
        }
    }

    /// Length in divisions of a quarter note split into `ScoreEditor.divisionsPerQuarter`.
    var durationDivisions: Int? {
        guard let base = ScoreEditor.divisions(for: noteType) else { return nil }
        var total = base
        var half = base
        for _ in 0..<dots { half /= 2; total += half }
        return total
    }
}

/// The ways the editor refuses a change, so the screen can say why.
nonisolated enum ScoreEditError: Error, Equatable, Sendable {
    /// The piece would run past the end of the measure.
    case doesNotFit
    case noSuchMeasure
    case noSuchNote
    case notAFinePlace
}

/// Edits a score she is writing, one measure at a time. It only does what she asks: nothing here
/// invents notes. Each staff keeps a single line of notes (chords of equal length are allowed) and
/// every gap is filled with rests so the measure always adds up.
nonisolated struct ScoreEditor: Equatable, Sendable {
    /// Divisions per quarter note: 4 gives a sixteenth note as the smallest step.
    static let divisionsPerQuarter = 4

    private(set) var score: MusicScore
    private var undoStack: [MusicScore] = []
    private var redoStack: [MusicScore] = []

    /// A blank piece: one part, `measureCount` empty measures, a single staff or a grand staff.
    static func blank(
        title: String = "", clef: MusicClef = .treble, isGrandStaff: Bool = false, measureCount: Int = 4,
        beatsPerMeasure: Int = 4, beatUnit: Int = 4, keyFifths: Int = 0, transposeSemitones: Int = 0
    ) -> ScoreEditor {
        var clefs: [Int: MusicClef] = [1: clef]
        if isGrandStaff { clefs = [1: .treble, 2: .bass] }
        let staffCount = isGrandStaff ? 2 : 1
        let measures = (1...max(1, measureCount)).map { number in
            var measure = MusicMeasure(
                number: String(number), notes: [], divisionsPerQuarter: divisionsPerQuarter, beatsPerMeasure: beatsPerMeasure,
                beatUnit: beatUnit, keyFifths: keyFifths, clefsByStaff: clefs, startsRepeat: false, endsRepeat: false,
                repeatPlayCount: 2, endingNumbers: [], tempoBeatsPerMinute: nil
            )
            measure.notes = (1...staffCount).flatMap { restFill(from: 0, to: measure.fullMeasureDivisions, staff: $0) }
            return measure
        }
        var part = MusicPart(id: "P1", name: "", staffCount: staffCount, measures: measures)
        part.transposeSemitones = transposeSemitones
        return ScoreEditor(score: MusicScore(title: title, composer: "", parts: [part], initialTempoBeatsPerMinute: 100))
    }

    init(score: MusicScore) { self.score = score }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    private var measures: [MusicMeasure] { score.parts.first?.measures ?? [] }

    // MARK: Durations

    static func divisions(for type: MusicNoteType) -> Int? {
        switch type {
        case .whole: return 16
        case .half: return 8
        case .quarter: return 4
        case .eighth: return 2
        case .sixteenth: return 1
        default: return nil
        }
    }

    private static let restSizes: [(MusicNoteType, Int)] = [(.whole, 16), (.half, 8), (.quarter, 4), (.eighth, 2), (.sixteenth, 1)]

    /// Rests that exactly fill `start..<end`, largest first.
    private static func restFill(from start: Int, to end: Int, staff: Int) -> [MusicNote] {
        var notes: [MusicNote] = []
        var position = start
        while position < end {
            let remaining = end - position
            guard let size = restSizes.first(where: { $0.1 <= remaining }) else { break }
            notes.append(MusicNote(
                pitch: nil, startDivision: position, durationDivisions: size.1, voice: 1, staffNumber: staff, noteType: size.0,
                dotCount: 0, isChordMember: false, isGraceNote: false, tiesToNext: false, tiedFromPrevious: false
            ))
            position += size.1
        }
        return notes
    }

    // MARK: Pitch from the page

    /// The pitch on a line or space of a staff. `y` is in staff spaces from the staff's top line; a
    /// nil `accidental` follows the key signature.
    static func pitch(atY y: Double, clef: MusicClef, keyFifths: Int, accidental: Int? = nil) -> MusicPitch {
        let position = StaffGeometry.topLineDiatonicPosition(for: clef) - Int((y * 2).rounded())
        let octave = Int((Double(position) / 7).rounded(.down))
        let index = ((position % 7) + 7) % 7
        let step = MusicPitchStep.allCases.first { $0.diatonicIndex == index } ?? .c
        return MusicPitch(step: step, alter: accidental ?? StaffGeometry.keySignatureAlter(for: step, fifths: keyFifths), octave: octave)
    }

    /// Snaps a place along a measure (0 at the left edge, 1 at the right) to the nearest step of
    /// `grid` divisions (a quarter note is 4), kept inside the measure.
    func snappedDivision(fractionAcrossMeasure fraction: Double, measure: Int, grid: Int = 1) -> Int? {
        guard measures.indices.contains(measure) else { return nil }
        let length = measures[measure].fullMeasureDivisions
        let step = max(grid, 1)
        let snapped = Int((fraction * Double(length) / Double(step)).rounded(.down)) * step
        return min(max(snapped, 0), max(length - 1, 0) / step * step)
    }

    // MARK: Editing

    /// Puts a note or rest at `startDivision` of a staff. Whatever it covers is replaced; a note
    /// joins an existing note of the same length at the same place as a chord.
    @discardableResult
    mutating func place(
        _ piece: WritablePiece, pitch: MusicPitch? = nil, measure measureIndex: Int, staff: Int, startDivision: Int
    ) -> Result<ScoreNoteID, ScoreEditError> {
        guard measures.indices.contains(measureIndex) else { return .failure(.noSuchMeasure) }
        guard let length = piece.durationDivisions, startDivision >= 0 else { return .failure(.notAFinePlace) }
        var measure = measures[measureIndex]
        guard startDivision + length <= measure.fullMeasureDivisions else { return .failure(.doesNotFit) }
        let isNote = !piece.isRest
        let newPitch = isNote ? (pitch ?? MusicPitch(step: .b, octave: 4)) : nil
        let new = MusicNote(
            pitch: newPitch, startDivision: startDivision, durationDivisions: length, voice: 1, staffNumber: staff,
            noteType: piece.noteType, dotCount: piece.dots, isChordMember: false, isGraceNote: false, tiesToNext: false, tiedFromPrevious: false
        )
        let onStaff = measure.notes.filter { $0.staffNumber == staff }
        let others = measure.notes.filter { $0.staffNumber != staff }
        var kept: [MusicNote]
        if isNote, onStaff.contains(where: { $0.startDivision == startDivision && $0.durationDivisions == length && !$0.isRest }) {
            // A second note of the same length at the same place makes a chord.
            guard !onStaff.contains(where: { $0.pitch == newPitch && $0.startDivision == startDivision }) else { return .failure(.notAFinePlace) }
            var member = new
            member = MusicNote(
                pitch: newPitch, startDivision: startDivision, durationDivisions: length, voice: 1, staffNumber: staff,
                noteType: piece.noteType, dotCount: piece.dots, isChordMember: true, isGraceNote: false, tiesToNext: false, tiedFromPrevious: false
            )
            kept = onStaff + [member]
        } else {
            let covered = startDivision..<(startDivision + length)
            let survivors = onStaff.filter { note in
                let range = note.startDivision..<(note.startDivision + max(note.durationDivisions, 1))
                return range.upperBound <= covered.lowerBound || range.lowerBound >= covered.upperBound
            }
            kept = survivors + [new]
        }
        remember()
        measure.notes = others + Self.refilled(kept, staff: staff, measureLength: measure.fullMeasureDivisions)
        measure.notes = Self.ordered(measure.notes)
        replace(measure: measure, at: measureIndex)
        let index = measure.notes.firstIndex { $0.staffNumber == staff && $0.startDivision == startDivision && $0.pitch == newPitch && $0.durationDivisions == length } ?? 0
        return .success(ScoreNoteID(partIndex: 0, measureIndex: measureIndex, noteIndex: index))
    }

    /// Removes a note (leaving a rest in its place); removing a rest does nothing.
    @discardableResult
    mutating func remove(_ id: ScoreNoteID) -> Result<Void, ScoreEditError> {
        guard measures.indices.contains(id.measureIndex), measures[id.measureIndex].notes.indices.contains(id.noteIndex) else { return .failure(.noSuchNote) }
        var measure = measures[id.measureIndex]
        let target = measure.notes[id.noteIndex]
        guard !target.isRest else { return .success(()) }
        remember()
        measure.notes.remove(at: id.noteIndex)
        let staff = target.staffNumber
        let onStaff = measure.notes.filter { $0.staffNumber == staff }
        let others = measure.notes.filter { $0.staffNumber != staff }
        measure.notes = Self.ordered(others + Self.refilled(onStaff, staff: staff, measureLength: measure.fullMeasureDivisions))
        replace(measure: measure, at: id.measureIndex)
        return .success(())
    }

    /// Changes a note's accidental (-1 flat, 0 natural, +1 sharp). Rests and missing notes are refused.
    @discardableResult
    mutating func setAccidental(_ alter: Int, for id: ScoreNoteID) -> Result<Void, ScoreEditError> {
        guard measures.indices.contains(id.measureIndex), measures[id.measureIndex].notes.indices.contains(id.noteIndex),
              let old = measures[id.measureIndex].notes[id.noteIndex].pitch else { return .failure(.noSuchNote) }
        var measure = measures[id.measureIndex]
        let note = measure.notes[id.noteIndex]
        remember()
        measure.notes[id.noteIndex] = MusicNote(
            pitch: MusicPitch(step: old.step, alter: alter, octave: old.octave), startDivision: note.startDivision,
            durationDivisions: note.durationDivisions, voice: note.voice, staffNumber: note.staffNumber, noteType: note.noteType,
            dotCount: note.dotCount, isChordMember: note.isChordMember, isGraceNote: note.isGraceNote,
            tiesToNext: note.tiesToNext, tiedFromPrevious: note.tiedFromPrevious
        )
        replace(measure: measure, at: id.measureIndex)
        return .success(())
    }

    /// Adds an empty measure at the end, copying the last one's key, time and clefs.
    mutating func addMeasure() {
        guard var last = measures.last else { return }
        remember()
        last.notes = (1...max(1, score.parts[0].staffCount)).flatMap { Self.restFill(from: 0, to: last.fullMeasureDivisions, staff: $0) }
        last = MusicMeasure(
            number: String(measures.count + 1), notes: last.notes, divisionsPerQuarter: last.divisionsPerQuarter,
            beatsPerMeasure: last.beatsPerMeasure, beatUnit: last.beatUnit, keyFifths: last.keyFifths,
            clefsByStaff: last.clefsByStaff, startsRepeat: false, endsRepeat: false, repeatPlayCount: 2, endingNumbers: [],
            tempoBeatsPerMinute: nil
        )
        score.parts[0].measures.append(last)
    }

    /// Changes the clef of one staff from a measure on (so she can fix a wrong first choice).
    mutating func setClef(_ clef: MusicClef, staff: Int) {
        remember()
        for index in score.parts[0].measures.indices { score.parts[0].measures[index].clefsByStaff[staff] = clef }
    }

    /// Runs a change on a copy of the score and keeps it only when it succeeds and changes something, as one undo step.
    /// Compose's edits all go through here, so a refused edit leaves the piece (and the undo list) untouched.
    @discardableResult
    mutating func edit(_ change: (inout MusicScore) -> Result<Void, ScoreEditError>) -> Result<Void, ScoreEditError> {
        var working = score
        let result = change(&working)
        if case .success = result, working != score {
            remember()
            score = working
        }
        return result
    }

    mutating func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(score)
        score = previous
    }

    mutating func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(score)
        score = next
    }

    // MARK: Helpers

    private mutating func remember() {
        undoStack.append(score)
        if undoStack.count > 100 { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    private mutating func replace(measure: MusicMeasure, at index: Int) { score.parts[0].measures[index] = measure }

    /// The staff's notes with every gap between them filled with rests.
    static func refilled(_ notes: [MusicNote], staff: Int, measureLength: Int) -> [MusicNote] {
        let sorted = notes.filter { !$0.isRest || $0.durationDivisions > 0 }.sorted { ($0.startDivision, $0.isChordMember ? 1 : 0) < ($1.startDivision, $1.isChordMember ? 1 : 0) }
        // Old rests are rebuilt from the gaps, so they never pile up or go stale.
        let sounding = sorted.filter { !$0.isRest }
        var result = sounding
        var cursor = 0
        for note in sounding where !note.isChordMember {
            if note.startDivision > cursor { result += restFill(from: cursor, to: note.startDivision, staff: staff) }
            cursor = max(cursor, note.startDivision + note.durationDivisions)
        }
        if cursor < measureLength { result += restFill(from: cursor, to: measureLength, staff: staff) }
        return result
    }

    /// Staff 1 first, each staff in time order, chord members right after their first note.
    private static func ordered(_ notes: [MusicNote]) -> [MusicNote] {
        notes.enumerated().sorted { lhs, rhs in
            let a = (lhs.element.staffNumber, lhs.element.startDivision, lhs.element.isChordMember ? 1 : 0, lhs.offset)
            let b = (rhs.element.staffNumber, rhs.element.startDivision, rhs.element.isChordMember ? 1 : 0, rhs.offset)
            return a < b
        }.map(\.element)
    }
}
