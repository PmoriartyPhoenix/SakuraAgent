import Foundation

/// Turns the notes of a MIDI file into a `MusicScore`: quantizes times, splits
/// hands across middle C, groups simultaneous notes into chords, spreads
/// overlapping notes over voices, cuts notes at barlines with ties, and fills
/// gaps with rests. MIDI has no notation, so rhythm is an approximation that
/// she can correct in the editor.
nonisolated enum MIDIScoreBuilder {
    /// Divisions per quarter note: 24 lets one measure hold 32nd notes (3) and
    /// triplets of eighth (8) and sixteenth (4) notes as whole numbers.
    static let divisionsPerQuarter = 24
    /// Notes at or above this MIDI number go to the upper staff (middle C).
    static let staffSplitMidiNumber = 60

    /// - Parameter pickupQuarterNotes: length of an incomplete first measure (an anacrusis), which
    ///   a MIDI file cannot state; 0 means the piece starts on a full measure.
    static func buildScore(from content: MIDIFileContent, fallbackTitle: String, pickupQuarterNotes: Double = 0) throws -> MusicScore {
        guard !content.notes.isEmpty else { throw MIDIImportError.noNotes }

        let beatsPerMeasure = content.beatsPerMeasure ?? 4
        let beatUnit = content.beatUnit ?? 4
        let keyFifths = content.keyFifths ?? 0
        let measureLength = divisionsPerQuarter * 4 * beatsPerMeasure / max(beatUnit, 1)
        guard measureLength > 0 else { throw MIDIImportError.malformedFile }

        // A pickup measure is built by shifting the music later so the first barline falls after it.
        let pickupDivisions = min(max(Int((pickupQuarterNotes * Double(divisionsPerQuarter)).rounded()), 0), measureLength - 1)
        let pickupShift = pickupDivisions > 0 ? measureLength - pickupDivisions : 0

        // Quantize every note; a note is at least one division long.
        let quantized = content.notes.map { span -> QuantizedNote in
            let start = quantize(ticks: span.startTick, ticksPerQuarter: content.ticksPerQuarterNote) + pickupShift
            let rawEnd = quantize(ticks: span.endTick, ticksPerQuarter: content.ticksPerQuarterNote) + pickupShift
            return QuantizedNote(start: start, end: max(rawEnd, start + 1), midiNumber: span.midiNumber)
        }

        // One staff when all notes sit on one side of middle C, otherwise two.
        let hasUpper = quantized.contains { $0.midiNumber >= staffSplitMidiNumber }
        let hasLower = quantized.contains { $0.midiNumber < staffSplitMidiNumber }
        let staffCount = (hasUpper && hasLower) ? 2 : 1
        func staffNumber(for midiNumber: Int) -> Int {
            guard staffCount == 2 else { return 1 }
            return midiNumber >= staffSplitMidiNumber ? 1 : 2
        }

        let lastEnd = quantized.map(\.end).max() ?? 0
        let measureCount = max(1, (lastEnd + measureLength - 1) / measureLength)

        var measureNotes = Array(repeating: [MusicNote](), count: measureCount)
        var voiceOffset = 0
        for staff in 1...staffCount {
            let staffNotes = quantized.filter { staffNumber(for: $0.midiNumber) == staff }
            guard !staffNotes.isEmpty else { continue }
            let voices = assignVoices(groupChords(staffNotes))
            for (voiceIndex, chords) in voices.enumerated() {
                let voiceNumber = voiceOffset + voiceIndex + 1
                let notes = notate(
                    chords: chords, measureLength: measureLength, measureCount: measureCount,
                    staff: staff, voice: voiceNumber, preferFlats: keyFifths < 0,
                    fillWithRests: voiceIndex == 0
                )
                for (measureIndex, notesInMeasure) in notes.enumerated() {
                    measureNotes[measureIndex].append(contentsOf: notesInMeasure)
                }
            }
            voiceOffset += voices.count
        }

        let upperClef: MusicClef = {
            guard staffCount == 1 else { return .treble }
            let sortedPitches = quantized.map(\.midiNumber).sorted()
            return sortedPitches[sortedPitches.count / 2] < 55 ? .bass : .treble
        }()
        let clefs: [Int: MusicClef] = staffCount == 2 ? [1: .treble, 2: .bass] : [1: upperClef]

        let measures = measureNotes.enumerated().map { measureIndex, allNotes in
            // In a pickup measure, drop the rests that stand in for the missing beats and
            // move the notes to the start of the measure.
            let notes = (measureIndex == 0 && pickupShift > 0)
                ? allNotes.filter { !($0.isRest && $0.startDivision < pickupShift) }.map { $0.movedEarlier(by: pickupShift) }
                : allNotes
            return MusicMeasure(
                number: String(pickupShift > 0 ? measureIndex : measureIndex + 1),
                notes: notes,
                divisionsPerQuarter: divisionsPerQuarter,
                beatsPerMeasure: beatsPerMeasure,
                beatUnit: beatUnit,
                keyFifths: keyFifths,
                clefsByStaff: clefs,
                startsRepeat: false,
                endsRepeat: false,
                repeatPlayCount: 2,
                endingNumbers: [],
                tempoBeatsPerMinute: measureIndex == 0 ? content.tempoBeatsPerMinute : nil
            )
        }
        let part = MusicPart(id: "P1", name: staffCount == 2 ? "Piano" : "Instrument", staffCount: staffCount, measures: measures)
        return MusicScore(
            title: content.title ?? fallbackTitle,
            composer: "",
            parts: [part],
            initialTempoBeatsPerMinute: content.tempoBeatsPerMinute
        )
    }

    // MARK: Quantizing

    /// Snaps a tick position to a 16th-note grid or a triplet grid, whichever is closer.
    static func quantize(ticks: Int, ticksPerQuarter: Int) -> Int {
        let exact = Double(ticks) * Double(divisionsPerQuarter) / Double(ticksPerQuarter)
        let sixteenthGrid = (exact / 6).rounded() * 6
        let tripletGrid = (exact / 8).rounded() * 8
        return Int(abs(sixteenthGrid - exact) <= abs(tripletGrid - exact) ? sixteenthGrid : tripletGrid)
    }

    // MARK: Chords and voices

    private struct QuantizedNote {
        let start: Int
        let end: Int
        let midiNumber: Int
    }

    /// Notes that start and end together on one staff.
    private struct Chord {
        let start: Int
        let end: Int
        let midiNumbers: [Int]
    }

    private static func groupChords(_ notes: [QuantizedNote]) -> [Chord] {
        struct Key: Hashable { let start: Int; let end: Int }
        let grouped = Dictionary(grouping: notes) { Key(start: $0.start, end: $0.end) }
        return grouped
            .map { Chord(start: $0.key.start, end: $0.key.end, midiNumbers: $0.value.map(\.midiNumber).sorted()) }
            .sorted { ($0.start, $0.end) < ($1.start, $1.end) }
    }

    /// Puts each chord in the first voice that is free when it starts.
    private static func assignVoices(_ chords: [Chord]) -> [[Chord]] {
        var voices: [[Chord]] = []
        for chord in chords {
            if let index = voices.firstIndex(where: { ($0.last?.end ?? 0) <= chord.start }) {
                voices[index].append(chord)
            } else {
                voices.append([chord])
            }
        }
        return voices
    }

    // MARK: Notation

    /// Durations that can be written as one note or rest, longest first.
    private static let writableDurations: [(divisions: Int, type: MusicNoteType, dots: Int)] = [
        (96, .whole, 0), (72, .half, 1), (48, .half, 0), (36, .quarter, 1), (24, .quarter, 0),
        (18, .eighth, 1), (16, .quarter, 0), (12, .eighth, 0), (9, .sixteenth, 1), (8, .eighth, 0),
        (6, .sixteenth, 0), (4, .sixteenth, 0), (3, .thirtySecond, 0), (2, .thirtySecond, 0),
        (1, .sixtyFourth, 0)
    ]

    /// Splits a duration into writable pieces, longest first.
    static func writablePieces(of duration: Int) -> [(divisions: Int, type: MusicNoteType, dots: Int)] {
        var remaining = duration
        var pieces: [(divisions: Int, type: MusicNoteType, dots: Int)] = []
        while remaining > 0 {
            guard let piece = writableDurations.first(where: { $0.divisions <= remaining }) else { break }
            pieces.append(piece)
            remaining -= piece.divisions
        }
        return pieces
    }

    /// Notes for one voice, per measure: chords cut at barlines with ties,
    /// long durations split into writable pieces, and (for the first voice of
    /// a staff) rests filling every gap.
    private static func notate(
        chords: [Chord], measureLength: Int, measureCount: Int, staff: Int, voice: Int,
        preferFlats: Bool, fillWithRests: Bool
    ) -> [[MusicNote]] {
        var perMeasure = Array(repeating: [MusicNote](), count: measureCount)
        // Where in each measure the voice is occupied until, to place rests.
        var occupiedUntil = Array(repeating: 0, count: measureCount)

        for chord in chords {
            let firstMeasure = chord.start / measureLength
            let lastMeasure = min(measureCount - 1, (chord.end - 1) / measureLength)
            guard firstMeasure <= lastMeasure else { continue }

            for measureIndex in firstMeasure...lastMeasure {
                let measureStart = measureIndex * measureLength
                let segmentStart = max(chord.start, measureStart) - measureStart
                let segmentEnd = min(chord.end, measureStart + measureLength) - measureStart
                let continuesFromPrevious = chord.start < measureStart
                let continuesToNext = chord.end > measureStart + measureLength

                if fillWithRests, segmentStart > occupiedUntil[measureIndex] {
                    perMeasure[measureIndex].append(contentsOf: rests(
                        from: occupiedUntil[measureIndex], to: segmentStart, staff: staff, voice: voice
                    ))
                }

                var position = segmentStart
                let pieces = writablePieces(of: segmentEnd - segmentStart)
                for (pieceIndex, piece) in pieces.enumerated() {
                    let isFirstPiece = pieceIndex == 0
                    let isLastPiece = pieceIndex == pieces.count - 1
                    for (noteIndex, midiNumber) in chord.midiNumbers.enumerated() {
                        perMeasure[measureIndex].append(MusicNote(
                            pitch: MusicPitch.fromMidiNumber(midiNumber, preferFlats: preferFlats),
                            startDivision: position,
                            durationDivisions: piece.divisions,
                            voice: voice,
                            staffNumber: staff,
                            noteType: piece.type,
                            dotCount: piece.dots,
                            isChordMember: noteIndex > 0,
                            isGraceNote: false,
                            tiesToNext: !isLastPiece || continuesToNext,
                            tiedFromPrevious: !isFirstPiece || continuesFromPrevious
                        ))
                    }
                    position += piece.divisions
                }
                occupiedUntil[measureIndex] = max(occupiedUntil[measureIndex], segmentEnd)
            }
        }

        // Trailing rests up to each barline (and whole-measure rests for empty measures).
        if fillWithRests {
            for measureIndex in 0..<measureCount where occupiedUntil[measureIndex] < measureLength {
                perMeasure[measureIndex].append(contentsOf: rests(
                    from: occupiedUntil[measureIndex], to: measureLength, staff: staff, voice: voice
                ))
            }
        }
        return perMeasure
    }

    private static func rests(from start: Int, to end: Int, staff: Int, voice: Int) -> [MusicNote] {
        var position = start
        return writablePieces(of: end - start).map { piece in
            defer { position += piece.divisions }
            return MusicNote(
                pitch: nil, startDivision: position, durationDivisions: piece.divisions,
                voice: voice, staffNumber: staff, noteType: piece.type, dotCount: piece.dots,
                isChordMember: false, isGraceNote: false, tiesToNext: false, tiedFromPrevious: false
            )
        }
    }
}

nonisolated extension MusicNote {
    /// The same note starting `divisions` earlier in its measure.
    func movedEarlier(by divisions: Int) -> MusicNote {
        var moved = MusicNote(
            pitch: pitch, startDivision: max(startDivision - divisions, 0), durationDivisions: durationDivisions,
            voice: voice, staffNumber: staffNumber, noteType: noteType, dotCount: dotCount,
            isChordMember: isChordMember, isGraceNote: isGraceNote, tiesToNext: tiesToNext, tiedFromPrevious: tiedFromPrevious
        )
        moved.tuplet = tuplet
        moved.slurStartCount = slurStartCount
        moved.slurStopCount = slurStopCount
        return moved
    }
}
