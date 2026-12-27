import Foundation

/// A place in the piece: a measure and a division inside it (a quarter note is `ScoreEditor.divisionsPerQuarter`).
nonisolated struct ScorePosition: Hashable, Comparable, Sendable {
    let measure: Int
    let division: Int

    static func < (lhs: ScorePosition, rhs: ScorePosition) -> Bool { (lhs.measure, lhs.division) < (rhs.measure, rhs.division) }
}

/// Marks that last over time.
nonisolated enum SpanFamily: Equatable, Sendable {
    case hairpin(isCrescendo: Bool)
    case octaveShift(label: String, offset: Int)
    case pedal

    /// Whether two spans are the same kind of mark (a crescendo and a diminuendo are both hairpins).
    func isSameKind(as other: SpanFamily) -> Bool {
        switch (self, other) {
        case (.hairpin, .hairpin), (.octaveShift, .octaveShift), (.pedal, .pedal): return true
        default: return false
        }
    }
}

/// A span as the score holds it: a start mark and an end mark on one staff. Resizing moves only the end.
nonisolated struct ComposeSpan: Equatable, Sendable {
    let family: SpanFamily
    let staff: Int
    let start: ScorePosition
    let end: ScorePosition
}

/// Every Compose change to a piece, as plain functions on a copy of the score. `ScoreEditor.edit` keeps the copy only when
/// the change succeeds, so a refused change leaves the piece and its undo list alone. Nothing here invents notes.
nonisolated enum ComposeEdits {
    typealias Outcome = Result<Void, ScoreEditError>
    static let dynamics = ["pp", "p", "mp", "mf", "f", "ff", "sfz"]

    // MARK: Positions

    private static func measures(_ score: MusicScore) -> [MusicMeasure] { score.parts.first?.measures ?? [] }

    /// The place `divisions` after `position` (before it when negative), kept inside the piece.
    static func position(_ position: ScorePosition, plus divisions: Int, in score: MusicScore) -> ScorePosition {
        let all = measures(score)
        guard !all.isEmpty else { return position }
        let total = all.reduce(0) { $0 + $1.fullMeasureDivisions }
        var remaining = min(max(linear(position, in: score) + divisions, 0), max(total - 1, 0))
        for (index, measure) in all.enumerated() {
            if remaining < measure.fullMeasureDivisions { return ScorePosition(measure: index, division: remaining) }
            remaining -= measure.fullMeasureDivisions
        }
        return ScorePosition(measure: all.count - 1, division: max(all[all.count - 1].fullMeasureDivisions - 1, 0))
    }

    /// Divisions from the start of the piece, so positions in different measures can be compared and subtracted.
    static func linear(_ position: ScorePosition, in score: MusicScore) -> Int {
        let all = measures(score)
        return all.prefix(position.measure).reduce(0) { $0 + $1.fullMeasureDivisions } + position.division
    }

    static func isValid(_ position: ScorePosition, in score: MusicScore) -> Bool {
        let all = measures(score)
        return all.indices.contains(position.measure) && (0..<max(all[position.measure].fullMeasureDivisions, 1)).contains(position.division)
    }

    /// Rounds a division to the nearest multiple of `grid` (a beat is 4), never past the measure.
    static func snapped(_ position: ScorePosition, grid: Int, in score: MusicScore) -> ScorePosition {
        let all = measures(score)
        guard all.indices.contains(position.measure), grid > 1 else { return position }
        let length = all[position.measure].fullMeasureDivisions
        let rounded = Int((Double(position.division) / Double(grid)).rounded()) * grid
        // Rounding up to the barline is the start of the next measure.
        if rounded >= length { return position.measure + 1 < all.count ? ScorePosition(measure: position.measure + 1, division: 0) : ScorePosition(measure: position.measure, division: max(length - 1, 0)) }
        return ScorePosition(measure: position.measure, division: max(rounded, 0))
    }

    // MARK: Spans

    /// All spans, found by pairing each start mark with the next end mark of its kind on the same staff.
    static func spans(in score: MusicScore) -> [ComposeSpan] {
        struct Mark { let position: ScorePosition; let staff: Int; let kind: MusicDirectionKind }
        var marks: [Mark] = []
        for (measureIndex, measure) in measures(score).enumerated() {
            for direction in measure.directions {
                marks.append(Mark(position: ScorePosition(measure: measureIndex, division: direction.startDivision), staff: direction.staffNumber, kind: direction.kind))
            }
        }
        marks.sort { $0.position < $1.position }
        var result: [ComposeSpan] = []
        for (index, mark) in marks.enumerated() {
            let family: SpanFamily
            switch mark.kind {
            case .wedgeStart(let isCrescendo): family = .hairpin(isCrescendo: isCrescendo)
            case .octaveShiftStart(let label, let offset): family = .octaveShift(label: label, offset: offset)
            case .pedalStart: family = .pedal
            default: continue
            }
            let end = marks[(index + 1)...].first { later in
                guard later.staff == mark.staff, later.position > mark.position else { return false }
                switch (family, later.kind) {
                case (.hairpin, .wedgeStop), (.octaveShift, .octaveShiftStop), (.pedal, .pedalStop): return true
                default: return false
                }
            }
            result.append(ComposeSpan(family: family, staff: mark.staff, start: mark.position, end: end?.position ?? mark.position))
        }
        return result.filter { $0.end > $0.start }
    }

    private static func startKind(for family: SpanFamily) -> MusicDirectionKind {
        switch family {
        case .hairpin(let isCrescendo): return .wedgeStart(isCrescendo: isCrescendo)
        case .octaveShift(let label, let offset): return .octaveShiftStart(label: label, octaveOffset: offset)
        case .pedal: return .pedalStart
        }
    }

    private static func stopKind(for family: SpanFamily) -> MusicDirectionKind {
        switch family {
        case .hairpin: return .wedgeStop
        case .octaveShift: return .octaveShiftStop
        case .pedal: return .pedalStop
        }
    }

    private static func addDirection(_ kind: MusicDirectionKind, at position: ScorePosition, staff: Int, in score: inout MusicScore) {
        score.parts[0].measures[position.measure].directions.append(MusicDirection(startDivision: position.division, staffNumber: staff, kind: kind))
    }

    private static func removeDirection(_ kind: MusicDirectionKind, at position: ScorePosition, staff: Int, in score: inout MusicScore) {
        score.parts[0].measures[position.measure].directions.removeAll {
            $0.startDivision == position.division && $0.staffNumber == staff && $0.kind == kind
        }
    }

    /// Drops a span on a staff. It must start before it ends, inside the piece, and not overlap one of its own kind.
    static func addSpan(_ family: SpanFamily, staff: Int, from start: ScorePosition, to end: ScorePosition, in score: inout MusicScore) -> Outcome {
        guard isValid(start, in: score), isValid(end, in: score) else { return .failure(.noSuchMeasure) }
        guard end > start else { return .failure(.notAFinePlace) }
        guard (1...max(score.parts[0].staffCount, 1)).contains(staff) else { return .failure(.noSuchNote) }
        let overlaps = spans(in: score).contains { $0.staff == staff && $0.family.isSameKind(as: family) && $0.start < end && start < $0.end }
        guard !overlaps else { return .failure(.notAFinePlace) }
        addDirection(startKind(for: family), at: start, staff: staff, in: &score)
        addDirection(stopKind(for: family), at: end, staff: staff, in: &score)
        refreshOctaveShifts(in: &score)
        return .success(())
    }

    /// Moves a span's end to `newEnd`, snapped to `grid`, and keeps it after its start, inside the piece and clear of the next span.
    static func resizeSpan(_ span: ComposeSpan, to newEnd: ScorePosition, grid: Int = 4, in score: inout MusicScore) -> Outcome {
        guard spans(in: score).contains(span) else { return .failure(.noSuchNote) }
        guard isValid(newEnd, in: score) else { return .failure(.noSuchMeasure) }
        let target = snapped(newEnd, grid: grid, in: score)
        guard target > span.start else { return .failure(.notAFinePlace) }
        let blocked = spans(in: score).contains { $0 != span && $0.staff == span.staff && $0.family.isSameKind(as: span.family) && $0.start < target && span.start < $0.end }
        guard !blocked else { return .failure(.notAFinePlace) }
        removeDirection(stopKind(for: span.family), at: span.end, staff: span.staff, in: &score)
        addDirection(stopKind(for: span.family), at: target, staff: span.staff, in: &score)
        refreshOctaveShifts(in: &score)
        return .success(())
    }

    static func removeSpan(_ span: ComposeSpan, in score: inout MusicScore) -> Outcome {
        guard spans(in: score).contains(span) else { return .failure(.noSuchNote) }
        removeDirection(startKind(for: span.family), at: span.start, staff: span.staff, in: &score)
        removeDirection(stopKind(for: span.family), at: span.end, staff: span.staff, in: &score)
        refreshOctaveShifts(in: &score)
        return .success(())
    }

    /// Notes under an 8va or 8vb bracket are drawn an octave away; this keeps that in step with where the brackets are.
    private static func refreshOctaveShifts(in score: inout MusicScore) {
        let octaveSpans = spans(in: score).filter { if case .octaveShift = $0.family { return true } else { return false } }
        for measureIndex in score.parts[0].measures.indices {
            for noteIndex in score.parts[0].measures[measureIndex].notes.indices {
                let note = score.parts[0].measures[measureIndex].notes[noteIndex]
                let position = ScorePosition(measure: measureIndex, division: note.startDivision)
                var offset = 0
                for span in octaveSpans where span.staff == note.staffNumber && span.start <= position && position < span.end {
                    if case .octaveShift(_, let shift) = span.family { offset = shift }
                }
                score.parts[0].measures[measureIndex].notes[noteIndex].writtenOctaveOffset = offset
            }
        }
    }

    // MARK: Marks on one note

    private static func updateNote(_ id: ScoreNoteID, in score: inout MusicScore, _ change: (inout MusicNote) -> Void) -> Outcome {
        guard score.parts.indices.contains(id.partIndex), score.parts[id.partIndex].measures.indices.contains(id.measureIndex),
              score.parts[id.partIndex].measures[id.measureIndex].notes.indices.contains(id.noteIndex) else { return .failure(.noSuchNote) }
        guard !score.parts[id.partIndex].measures[id.measureIndex].notes[id.noteIndex].isRest else { return .failure(.noSuchNote) }
        change(&score.parts[id.partIndex].measures[id.measureIndex].notes[id.noteIndex])
        return .success(())
    }

    static func setArticulation(_ articulation: MusicArticulation, on: Bool, for id: ScoreNoteID, in score: inout MusicScore) -> Outcome {
        updateNote(id, in: &score) { note in
            note.articulations.removeAll { $0 == articulation }
            if on { note.articulations.append(articulation) }
        }
    }

    /// One ornament at a time: a new one replaces the old.
    static func setOrnament(_ ornament: MusicOrnament?, for id: ScoreNoteID, in score: inout MusicScore) -> Outcome {
        updateNote(id, in: &score) { note in note.ornaments = ornament.map { [$0] } ?? [] }
    }

    static func setFingering(_ text: String?, for id: ScoreNoteID, in score: inout MusicScore) -> Outcome {
        updateNote(id, in: &score) { $0.fingering = text }
    }

    static func setArpeggio(_ on: Bool, for id: ScoreNoteID, in score: inout MusicScore) -> Outcome {
        updateNote(id, in: &score) { $0.isArpeggiated = on }
    }

    static func setTremolo(slashes: Int, for id: ScoreNoteID, in score: inout MusicScore) -> Outcome {
        guard (0...3).contains(slashes) else { return .failure(.notAFinePlace) }
        return updateNote(id, in: &score) { $0.tremoloSlashes = slashes }
    }

    static func setAccidental(_ alter: Int, for id: ScoreNoteID, in score: inout MusicScore) -> Outcome {
        guard (-1...1).contains(alter) else { return .failure(.notAFinePlace) }
        return updateNote(id, in: &score) { note in
            if let old = note.pitch { note.pitch = MusicPitch(step: old.step, alter: alter, octave: old.octave) }
        }
    }

    /// A glissando from this note to the next one on its staff.
    static func setGlissando(_ on: Bool, for id: ScoreNoteID, in score: inout MusicScore) -> Outcome {
        guard let next = nextSoundingNote(after: id, in: score) else { return .failure(.notAFinePlace) }
        _ = updateNote(id, in: &score) { $0.glissandoStarts = on }
        return updateNote(next, in: &score) { $0.glissandoStops = on }
    }

    // MARK: Ties and slurs

    /// The next sounding note on the same staff, in this measure or a later one.
    static func nextSoundingNote(after id: ScoreNoteID, in score: MusicScore, skipping count: Int = 0) -> ScoreNoteID? {
        guard let part = score.parts[safe: id.partIndex], let measure = part.measures[safe: id.measureIndex], let note = measure.notes[safe: id.noteIndex], !note.isRest else { return nil }
        var remaining = count
        var found: ScoreNoteID?
        var current = (note.startDivision, id.measureIndex)
        for measureIndex in id.measureIndex..<part.measures.count {
            let candidates = part.measures[measureIndex].notes.enumerated().filter { _, other in
                other.staffNumber == note.staffNumber && !other.isRest && !other.isChordMember &&
                    (measureIndex > current.1 || other.startDivision > current.0)
            }.sorted { $0.element.startDivision < $1.element.startDivision }
            for candidate in candidates {
                if remaining == 0 { found = ScoreNoteID(partIndex: id.partIndex, measureIndex: measureIndex, noteIndex: candidate.offset); return found }
                remaining -= 1
            }
            current = (-1, measureIndex + 1)
        }
        return found
    }

    /// Ties a note to the next note of the same pitch; refused when the next note is a different pitch.
    static func setTie(_ on: Bool, for id: ScoreNoteID, in score: inout MusicScore) -> Outcome {
        guard let next = nextSoundingNote(after: id, in: score),
              let pitch = score.parts[id.partIndex].measures[id.measureIndex].notes[id.noteIndex].pitch,
              score.parts[next.partIndex].measures[next.measureIndex].notes[next.noteIndex].pitch == pitch else { return .failure(.notAFinePlace) }
        _ = updateNote(id, in: &score) { $0.tiesToNext = on }
        return updateNote(next, in: &score) { $0.tiedFromPrevious = on }
    }

    /// A slur over `noteCount` notes starting at this one.
    static func addSlur(noteCount: Int, from id: ScoreNoteID, in score: inout MusicScore) -> Outcome {
        guard noteCount >= 2, let last = nextSoundingNote(after: id, in: score, skipping: noteCount - 2) else { return .failure(.notAFinePlace) }
        _ = updateNote(id, in: &score) { $0.slurStartCount += 1 }
        return updateNote(last, in: &score) { $0.slurStopCount += 1 }
    }

    /// Takes off the slurs that start on this note, and the matching ends.
    static func removeSlurs(startingAt id: ScoreNoteID, in score: inout MusicScore) -> Outcome {
        guard let note = score.parts[safe: id.partIndex]?.measures[safe: id.measureIndex]?.notes[safe: id.noteIndex], note.slurStartCount > 0 else { return .failure(.noSuchNote) }
        var toRemove = note.slurStartCount
        _ = updateNote(id, in: &score) { $0.slurStartCount = 0 }
        var cursor = id
        // Each slur's end is the first later note carrying one; take them off in order.
        while toRemove > 0, let next = nextSoundingNote(after: cursor, in: score) {
            let stops = score.parts[next.partIndex].measures[next.measureIndex].notes[next.noteIndex].slurStopCount
            if stops > 0 {
                let removed = min(stops, toRemove)
                _ = updateNote(next, in: &score) { $0.slurStopCount -= removed }
                toRemove -= removed
            }
            cursor = next
        }
        return .success(())
    }

    // MARK: Marks between notes

    static func setDynamic(_ text: String?, at position: ScorePosition, staff: Int, in score: inout MusicScore) -> Outcome {
        guard isValid(position, in: score) else { return .failure(.noSuchMeasure) }
        if let text, !dynamics.contains(text) { return .failure(.notAFinePlace) }
        score.parts[0].measures[position.measure].directions.removeAll {
            guard $0.startDivision == position.division, $0.staffNumber == staff, case .dynamic = $0.kind else { return false }
            return true
        }
        if let text { addDirection(.dynamic(text), at: position, staff: staff, in: &score) }
        return .success(())
    }

    /// Words in the music, such as "dolce" or "rit.". A tempo word like "Allegro" is the same kind of mark.
    static func setWords(_ text: String, at position: ScorePosition, staff: Int, in score: inout MusicScore) -> Outcome {
        guard isValid(position, in: score) else { return .failure(.noSuchMeasure) }
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count <= 40 else { return .failure(.notAFinePlace) }
        addDirection(.words(clean), at: position, staff: staff, in: &score)
        return .success(())
    }

    // MARK: Measures

    /// Divisions in a measure of `beats`/`unit`, or nil when it cannot be written in whole divisions.
    static func measureDivisions(beats: Int, unit: Int) -> Int? {
        guard (1...32).contains(beats), [2, 4, 8, 16].contains(unit) else { return nil }
        let total = ScoreEditor.divisionsPerQuarter * 4 * beats
        return total % unit == 0 ? total / unit : nil
    }

    /// Whether every measure from `fromMeasure` on could change to this time signature without cutting a note off.
    static func canChangeTimeSignature(beats: Int, unit: Int, fromMeasure: Int, in score: MusicScore) -> Bool {
        guard let length = measureDivisions(beats: beats, unit: unit) else { return false }
        return measures(score).indices.contains(fromMeasure) && measures(score)[fromMeasure...].allSatisfy { measure in
            measure.notes.allSatisfy { $0.isRest || $0.startDivision + $0.durationDivisions <= length }
        }
    }

    /// Changes the time signature from a measure to the end of the piece. Refused when a note would no longer fit.
    static func setTimeSignature(beats: Int, unit: Int, symbol: MusicTimeSymbol = .numbers, fromMeasure: Int, in score: inout MusicScore) -> Outcome {
        guard let length = measureDivisions(beats: beats, unit: unit) else { return .failure(.notAFinePlace) }
        guard measures(score).indices.contains(fromMeasure) else { return .failure(.noSuchMeasure) }
        guard canChangeTimeSignature(beats: beats, unit: unit, fromMeasure: fromMeasure, in: score) else { return .failure(.doesNotFit) }
        let staffCount = max(score.parts[0].staffCount, 1)
        for index in fromMeasure..<score.parts[0].measures.count {
            var measure = score.parts[0].measures[index]
            measure.beatsPerMeasure = beats
            measure.beatUnit = unit
            measure.timeSymbol = symbol
            let sounding = measure.notes.filter { !$0.isRest }
            measure.notes = (1...staffCount).flatMap { staff in
                ScoreEditor.refilled(sounding.filter { $0.staffNumber == staff }, staff: staff, measureLength: length)
            }
            measure.notes.sort { ($0.staffNumber, $0.startDivision, $0.isChordMember ? 1 : 0) < ($1.staffNumber, $1.startDivision, $1.isChordMember ? 1 : 0) }
            score.parts[0].measures[index] = measure
        }
        // Directions placed after the new, shorter end of a measure would float off the page.
        for index in fromMeasure..<score.parts[0].measures.count {
            score.parts[0].measures[index].directions.removeAll { $0.startDivision >= length }
        }
        return .success(())
    }

    static func setKeySignature(fifths: Int, isMinor: Bool, fromMeasure: Int, in score: inout MusicScore) -> Outcome {
        guard (-7...7).contains(fifths) else { return .failure(.notAFinePlace) }
        guard measures(score).indices.contains(fromMeasure) else { return .failure(.noSuchMeasure) }
        for index in fromMeasure..<score.parts[0].measures.count {
            score.parts[0].measures[index].keyFifths = fifths
            score.parts[0].measures[index].keyIsMinor = isMinor
        }
        return .success(())
    }

    static func setClef(_ clef: MusicClef, staff: Int, fromMeasure: Int, in score: inout MusicScore) -> Outcome {
        guard measures(score).indices.contains(fromMeasure) else { return .failure(.noSuchMeasure) }
        guard (1...max(score.parts[0].staffCount, 1)).contains(staff) else { return .failure(.noSuchNote) }
        for index in fromMeasure..<score.parts[0].measures.count { score.parts[0].measures[index].clefsByStaff[staff] = clef }
        return .success(())
    }

    static func setRepeatStart(_ on: Bool, measure: Int, in score: inout MusicScore) -> Outcome {
        guard measures(score).indices.contains(measure) else { return .failure(.noSuchMeasure) }
        score.parts[0].measures[measure].startsRepeat = on
        return .success(())
    }

    static func setRepeatEnd(_ on: Bool, playCount: Int = 2, measure: Int, in score: inout MusicScore) -> Outcome {
        guard measures(score).indices.contains(measure), (2...9).contains(playCount) else { return .failure(.noSuchMeasure) }
        score.parts[0].measures[measure].endsRepeat = on
        score.parts[0].measures[measure].repeatPlayCount = playCount
        return .success(())
    }

    static func setEnding(_ numbers: [Int], measure: Int, in score: inout MusicScore) -> Outcome {
        guard measures(score).indices.contains(measure), numbers.allSatisfy({ (1...9).contains($0) }) else { return .failure(.noSuchMeasure) }
        score.parts[0].measures[measure].endingNumbers = numbers
        return .success(())
    }

    static func setBarStyle(_ style: MusicBarStyle, measure: Int, in score: inout MusicScore) -> Outcome {
        guard measures(score).indices.contains(measure) else { return .failure(.noSuchMeasure) }
        score.parts[0].measures[measure].endBarStyle = style
        return .success(())
    }

    static func setTempo(_ beatsPerMinute: Double?, in score: inout MusicScore) -> Outcome {
        if let beatsPerMinute, !(20...400).contains(beatsPerMinute) { return .failure(.notAFinePlace) }
        score.initialTempoBeatsPerMinute = beatsPerMinute
        if !score.parts[0].measures.isEmpty { score.parts[0].measures[0].tempoBeatsPerMinute = beatsPerMinute }
        return .success(())
    }
}
