import Foundation

/// One sounding note, ready for a synthesizer or for Play Along to expect.
/// Times are in quarter notes from the start of the piece *as played* (repeats
/// and jumps unfolded).
nonisolated struct PlaybackEvent: Equatable, Sendable {
    let partIndex: Int
    let staffNumber: Int
    let startQuarter: Double
    var durationQuarters: Double
    /// The pitch that actually sounds (a B♭ clarinet's written C sounds B♭).
    let midiNumber: Int
    /// MIDI-style loudness, 1 to 127.
    var velocity: Int
    /// The written note this came from (`nil` for none).
    let sourceNoteID: ScoreNoteID?
    /// `true` for the extra notes of a trill, mordent or turn, and for grace notes.
    let isDecoration: Bool

    var endQuarter: Double { startQuarter + durationQuarters }
}

nonisolated struct TempoChange: Equatable, Sendable {
    let quarter: Double
    let beatsPerMinute: Double
}

/// A pause (a fermata) lasting `extraQuarters` beyond the written length.
nonisolated struct PlaybackHold: Equatable, Sendable {
    let quarter: Double
    let extraQuarters: Double
}

/// Where a written measure starts in the played order (first part), so a cursor can follow time onto the page.
nonisolated struct PlaybackMeasureStart: Equatable, Sendable {
    let measureIndex: Int
    let startQuarter: Double
}

/// Everything needed to play a score or follow along with it.
nonisolated struct PlaybackTimeline: Sendable {
    var measureStarts: [PlaybackMeasureStart] = []
    var events: [PlaybackEvent] = []
    var tempoChanges: [TempoChange] = []
    var holds: [PlaybackHold] = []
    var totalQuarters = 0.0

    /// Tempo in force at a point, in quarter notes per minute.
    func beatsPerMinute(atQuarter quarter: Double) -> Double {
        tempoChanges.last { $0.quarter <= quarter + 1e-9 }?.beatsPerMinute ?? ScorePlaybackBuilder.defaultTempo
    }

    /// Seconds from the start for a time in quarter notes, following tempo
    /// changes and fermata holds. A hold delays everything after its start.
    func seconds(atQuarter quarter: Double) -> Double {
        var seconds = 0.0
        var cursor = 0.0
        var tempo = tempoChanges.first.map { $0.quarter <= 0 ? $0.beatsPerMinute : ScorePlaybackBuilder.defaultTempo } ?? ScorePlaybackBuilder.defaultTempo
        for change in tempoChanges where change.quarter > 0 && change.quarter < quarter {
            seconds += (change.quarter - cursor) * 60 / tempo
            cursor = change.quarter
            tempo = change.beatsPerMinute
        }
        seconds += (quarter - cursor) * 60 / tempo
        for hold in holds where hold.quarter < quarter - 1e-9 {
            seconds += hold.extraQuarters * 60 / beatsPerMinute(atQuarter: hold.quarter)
        }
        return seconds
    }
}

/// Turns a `MusicScore` into the notes that sound, giving every written mark
/// a playing meaning: dynamics and hairpins set loudness; articulations set
/// length and accent; trills, mordents and turns are spelled out; grace notes
/// take their time from the note they lead into; arpeggios roll upward;
/// fermatas pause; ties join; transposing parts sound at their real pitch;
/// repeats and jumps are followed; cue notes are silent.
nonisolated enum ScorePlaybackBuilder {
    static let defaultTempo = 100.0
    private static let defaultVelocity = 80
    private static let epsilon = 1e-9

    static func build(score: MusicScore) -> PlaybackTimeline {
        var timeline = PlaybackTimeline()
        for (partIndex, part) in score.parts.enumerated() {
            let order = PlaybackOrder.measureIndices(for: part.measures)
            var played: [PlayedMeasure] = []
            var offset = 0.0
            for (position, measureIndex) in order.enumerated() {
                let measure = part.measures[measureIndex]
                let length = length(of: measure, isFirstPlayed: position == 0)
                played.append(PlayedMeasure(index: measureIndex, startQuarter: offset, length: length))
                offset += length
            }
            timeline.totalQuarters = max(timeline.totalQuarters, offset)

            if partIndex == 0 { timeline.measureStarts = played.map { PlaybackMeasureStart(measureIndex: $0.index, startQuarter: $0.startQuarter) } }
            if partIndex == 0 { timeline.tempoChanges = tempoChanges(part: part, played: played, initial: score.initialTempoBeatsPerMinute) }
            let loudness = Loudness(part: part, played: played, endQuarter: offset)
            let result = events(part: part, partIndex: partIndex, played: played, loudness: loudness)
            timeline.events.append(contentsOf: result.events)
            timeline.holds.append(contentsOf: result.holds)
        }
        timeline.events.sort { ($0.startQuarter, $0.midiNumber) < ($1.startQuarter, $1.midiNumber) }
        timeline.holds.sort { $0.quarter < $1.quarter }
        return timeline
    }

    // MARK: Measures and tempo

    private struct PlayedMeasure {
        let index: Int
        let startQuarter: Double
        let length: Double
    }

    private static func length(of measure: MusicMeasure, isFirstPlayed: Bool) -> Double {
        let perQuarter = Double(max(measure.divisionsPerQuarter, 1))
        let full = Double(measure.fullMeasureDivisions) / perQuarter
        let content = measure.notes.map { Double($0.startDivision + $0.durationDivisions) / perQuarter }.max() ?? 0
        // A pickup (short first measure) lasts only as long as its notes.
        if isFirstPlayed, content > 0, content < full { return content }
        return max(full, content)
    }

    private static func tempoChanges(part: MusicPart, played: [PlayedMeasure], initial: Double?) -> [TempoChange] {
        var changes = [TempoChange(quarter: 0, beatsPerMinute: initial ?? defaultTempo)]
        for item in played {
            guard let tempo = part.measures[item.index].tempoBeatsPerMinute, tempo != changes.last?.beatsPerMinute else { continue }
            if item.startQuarter <= 0 { changes[0] = TempoChange(quarter: 0, beatsPerMinute: tempo) } else {
                changes.append(TempoChange(quarter: item.startQuarter, beatsPerMinute: tempo))
            }
        }
        return changes
    }

    // MARK: Loudness

    /// Loudness over time for one part: dynamic marks, hairpins and one-note accents.
    private struct Loudness {
        struct Wedge { let start: Double; let end: Double; let isCrescendo: Bool }
        var levels: [(quarter: Double, velocity: Int)] = []
        var wedges: [Wedge] = []
        var accents: [(quarter: Double, boost: Int)] = []

        init(part: MusicPart, played: [PlayedMeasure], endQuarter: Double) {
            var openWedge: (start: Double, isCrescendo: Bool)?
            for item in played {
                let measure = part.measures[item.index]
                let perQuarter = Double(max(measure.divisionsPerQuarter, 1))
                for direction in measure.directions.sorted(by: { $0.startDivision < $1.startDivision }) {
                    let quarter = item.startQuarter + Double(direction.startDivision) / perQuarter
                    switch direction.kind {
                    case .dynamic(let name):
                        if let velocity = ScorePlaybackBuilder.velocity(forDynamic: name) { levels.append((quarter, velocity)) }
                        if let boost = ScorePlaybackBuilder.accentBoost(forDynamic: name) { accents.append((quarter, boost)) }
                    case .wedgeStart(let isCrescendo):
                        openWedge = (quarter, isCrescendo)
                    case .wedgeStop:
                        if let open = openWedge, quarter > open.start { wedges.append(Wedge(start: open.start, end: quarter, isCrescendo: open.isCrescendo)) }
                        openWedge = nil
                    default:
                        break
                    }
                }
            }
            if let open = openWedge, endQuarter > open.start { wedges.append(Wedge(start: open.start, end: endQuarter, isCrescendo: open.isCrescendo)) }
            levels.sort { $0.quarter < $1.quarter }
        }

        func level(at quarter: Double) -> Int {
            levels.last { $0.quarter <= quarter + ScorePlaybackBuilder.epsilon }?.velocity ?? ScorePlaybackBuilder.defaultVelocity
        }

        func velocity(at quarter: Double) -> Int {
            var value = Double(level(at: quarter))
            if let wedge = wedges.first(where: { $0.start <= quarter + ScorePlaybackBuilder.epsilon && quarter < $0.end }) {
                let from = Double(level(at: wedge.start))
                // Head for the next marked dynamic, or about two steps louder or softer.
                let target = levels.first { $0.quarter >= wedge.end - ScorePlaybackBuilder.epsilon }.map { Double($0.velocity) }
                    ?? (wedge.isCrescendo ? from + 24 : from - 24)
                value = from + (target - from) * (quarter - wedge.start) / (wedge.end - wedge.start)
            }
            if let accent = accents.first(where: { abs($0.quarter - quarter) < 0.01 }) { value += Double(accent.boost) }
            return min(127, max(1, Int(value.rounded())))
        }
    }

    static func velocity(forDynamic name: String) -> Int? {
        switch name {
        case "pppp", "ppp": return 33
        case "pp": return 49
        case "p": return 64
        case "mp": return 80
        case "mf": return 96
        case "f": return 112
        case "ff": return 124
        case "fff", "ffff": return 127
        case "fp", "sfp", "sfpp": return 64
        default: return nil
        }
    }

    /// Dynamics that strike one note harder without changing the level.
    static func accentBoost(forDynamic name: String) -> Int? {
        switch name {
        case "sf", "sfz", "fz", "rf", "rfz", "sffz", "sfzp": return 28
        case "fp", "sfp", "sfpp": return 40
        default: return nil
        }
    }

    // MARK: Notes

    private static let graceNoteLength = 0.0625
    private static let arpeggioStagger = 0.0625
    private static let shortestOrnamentNote = 0.125

    private struct StaffAndStart: Hashable {
        let staffNumber: Int
        let startDivision: Int
    }

    private static func events(part: MusicPart, partIndex: Int, played: [PlayedMeasure], loudness: Loudness) -> (events: [PlaybackEvent], holds: [PlaybackHold]) {
        var events: [PlaybackEvent] = []
        var holds: [PlaybackHold] = []
        // A tied note keeps sounding: the index of the event to lengthen, by staff and pitch.
        struct TieKey: Hashable { let staffNumber: Int; let midiNumber: Int }
        var openTies: [TieKey: Int] = [:]

        for item in played {
            var measure = part.measures[item.index]
            // A "repeat the previous measure" sign plays the measure before it.
            if measure.measureRepeatSlashes == 1, item.index > 0, !measure.notes.contains(where: { !$0.isRest }) {
                measure.notes = part.measures[item.index - 1].notes
            }
            let perQuarter = Double(max(measure.divisionsPerQuarter, 1))
            let indices = measure.notes.indices.sorted { (measure.notes[$0].startDivision, $0) < (measure.notes[$1].startDivision, $1) }

            // Grace notes take time from the main notes they lead into.
            var graceGroups: [StaffAndStart: [Int]] = [:]
            for index in indices where measure.notes[index].isGraceNote && !measure.notes[index].isRest && !measure.notes[index].isCue {
                graceGroups[StaffAndStart(staffNumber: measure.notes[index].staffNumber, startDivision: measure.notes[index].startDivision), default: []].append(index)
            }
            // Rolled chords: pitch order position of each note within its chord.
            var chordOrder: [Int: Int] = [:]
            var chords: [StaffAndStart: [Int]] = [:]
            for index in indices where !measure.notes[index].isGraceNote && !measure.notes[index].isRest {
                chords[StaffAndStart(staffNumber: measure.notes[index].staffNumber, startDivision: measure.notes[index].startDivision), default: []].append(index)
            }
            for (_, members) in chords where members.contains(where: { measure.notes[$0].isArpeggiated }) {
                let sorted = members.sorted { (measure.notes[$0].pitch?.midiNumber ?? 0) < (measure.notes[$1].pitch?.midiNumber ?? 0) }
                for (position, member) in sorted.enumerated() { chordOrder[member] = position }
            }

            for index in indices {
                let note = measure.notes[index]
                guard let pitch = note.pitch, !note.isCue else { continue }
                let noteID = ScoreNoteID(partIndex: partIndex, measureIndex: item.index, noteIndex: index)
                let midi = part.soundingMidiNumber(forWritten: pitch)
                let key = StaffAndStart(staffNumber: note.staffNumber, startDivision: note.startDivision)
                var start = item.startQuarter + Double(note.startDivision) / perQuarter

                if note.isGraceNote {
                    guard let group = graceGroups[key], let position = group.firstIndex(of: index) else { continue }
                    let shifts = graceLengths(group: group, measure: measure, perQuarter: perQuarter)
                    events.append(PlaybackEvent(
                        partIndex: partIndex, staffNumber: note.staffNumber,
                        startQuarter: start + shifts.length * Double(position), durationQuarters: shifts.length,
                        midiNumber: midi, velocity: loudness.velocity(at: start), sourceNoteID: noteID, isDecoration: true
                    ))
                    continue
                }

                var duration = Double(note.durationDivisions) / perQuarter
                if let group = graceGroups[key] {
                    let steal = min(graceLengths(group: group, measure: measure, perQuarter: perQuarter).total, duration / 2)
                    start += steal
                    duration -= steal
                }
                if let order = chordOrder[index], order > 0 {
                    let delay = min(Double(order) * arpeggioStagger, duration / 2)
                    start += delay
                    duration -= delay
                }

                // A tied note lengthens the note it continues instead of striking again.
                let tieKey = TieKey(staffNumber: note.staffNumber, midiNumber: midi)
                if note.tiedFromPrevious, let open = openTies[tieKey] {
                    events[open].durationQuarters += duration
                    if !note.tiesToNext { openTies[tieKey] = nil }
                    continue
                }

                let velocity = loudness.velocity(at: item.startQuarter + Double(note.startDivision) / perQuarter)
                    + (note.articulations.contains(.marcato) ? 22 : (note.articulations.contains(.accent) ? 14 : 0))
                let clamped = min(127, max(1, velocity))
                let soundedLength = duration * lengthFactor(for: note.articulations)

                if note.ornaments.contains(.fermata) {
                    holds.append(PlaybackHold(quarter: start, extraQuarters: duration))
                }
                let ornamental = ornamentEvents(
                    note: note, pitch: pitch, midi: midi, start: start, duration: soundedLength, fifths: measure.keyFifths,
                    partIndex: partIndex, noteID: noteID, velocity: clamped
                )
                if let ornamental {
                    events.append(contentsOf: ornamental)
                } else {
                    events.append(PlaybackEvent(
                        partIndex: partIndex, staffNumber: note.staffNumber, startQuarter: start, durationQuarters: soundedLength,
                        midiNumber: midi, velocity: clamped, sourceNoteID: noteID, isDecoration: false
                    ))
                }
                if note.tiesToNext { openTies[tieKey] = events.count - 1 }
            }
        }
        return (events, holds)
    }

    /// Length of each grace note in a group and the total time they take.
    private static func graceLengths(group: [Int], measure: MusicMeasure, perQuarter: Double) -> (length: Double, total: Double) {
        let firstGrace = measure.notes[group[0]]
        // The main note's length caps an unslashed (appoggiatura) grace: half the note.
        let mainDuration = measure.notes
            .filter { !$0.isGraceNote && !$0.isRest && $0.staffNumber == firstGrace.staffNumber && $0.startDivision == firstGrace.startDivision }
            .map { Double($0.durationDivisions) / perQuarter }.max() ?? 1
        let count = Double(group.count)
        let length = firstGrace.isSlashedGrace ? graceNoteLength : min(mainDuration / (2 * count), 0.5)
        return (length, length * count)
    }

    private static func lengthFactor(for articulations: [MusicArticulation]) -> Double {
        if articulations.contains(.staccatissimo) { return 0.25 }
        if articulations.contains(.staccato) { return 0.5 }
        return 1
    }

    // MARK: Ornaments

    /// Semitones from `pitch` to the next note above or below it in the key.
    static func neighborSemitones(of pitch: MusicPitch, fifths: Int, above: Bool) -> Int {
        let letters = MusicPitchStep.allCases
        let neighbor = letters[(pitch.step.diatonicIndex + (above ? 1 : 6)) % 7]
        let neighborClass = neighbor.semitonesAboveC + StaffGeometry.keySignatureAlter(for: neighbor, fifths: fifths)
        let ownClass = pitch.step.semitonesAboveC + pitch.alter
        var distance = above ? neighborClass - ownClass : ownClass - neighborClass
        distance = ((distance % 12) + 12) % 12
        return (1...3).contains(distance) ? distance : 2
    }

    private static func ornamentEvents(
        note: MusicNote, pitch: MusicPitch, midi: Int, start: Double, duration: Double, fifths: Int,
        partIndex: Int, noteID: ScoreNoteID, velocity: Int
    ) -> [PlaybackEvent]? {
        guard let ornament = note.ornaments.first(where: { $0 != .fermata }) else { return nil }
        let upper = midi + neighborSemitones(of: pitch, fifths: fifths, above: true)
        let lower = midi - neighborSemitones(of: pitch, fifths: fifths, above: false)

        func event(_ pitchNumber: Int, _ at: Double, _ length: Double, decoration: Bool) -> PlaybackEvent {
            PlaybackEvent(
                partIndex: partIndex, staffNumber: note.staffNumber, startQuarter: at, durationQuarters: length,
                midiNumber: pitchNumber, velocity: velocity, sourceNoteID: noteID, isDecoration: decoration
            )
        }

        switch ornament {
        case .trill:
            // Alternate main and upper notes, always ending on the main note.
            var count = Int(duration / shortestOrnamentNote)
            guard count >= 3 else { return nil }
            if count % 2 == 0 { count -= 1 }
            let each = duration / Double(count)
            return (0..<count).map { step in
                event(step % 2 == 0 ? midi : upper, start + Double(step) * each, each, decoration: step > 0)
            }
        case .mordent, .invertedMordent:
            let short = min(shortestOrnamentNote, duration / 3)
            guard short > 0.02 else { return nil }
            let neighbor = ornament == .mordent ? lower : upper
            return [
                event(midi, start, short, decoration: false),
                event(neighbor, start + short, short, decoration: true),
                event(midi, start + 2 * short, duration - 2 * short, decoration: true),
            ]
        case .turn:
            let each = min(duration / 4, 0.25)
            guard each > 0.02 else { return nil }
            // Upper, main, lower, then the main note for the rest.
            return [
                event(upper, start, each, decoration: true),
                event(midi, start + each, each, decoration: true),
                event(lower, start + 2 * each, each, decoration: true),
                event(midi, start + 3 * each, duration - 3 * each, decoration: false),
            ]
        case .fermata:
            return nil
        }
    }
}
