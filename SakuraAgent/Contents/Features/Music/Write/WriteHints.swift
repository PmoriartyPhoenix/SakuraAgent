import Foundation

/// How much help the live hint strip gives. Help fades as she improves; a parent can set the start.
nonisolated enum WriteHintLevel: Int, CaseIterable, Comparable, Sendable {
    /// Names the pitch heard ("near E4, a bit flat").
    case pitchName = 0
    /// Says only where on the staff it is (above, below, or which part), not the letter.
    case staffRegion = 1
    /// No live hint; she only gets the check afterwards.
    case checkOnly = 2

    static func < (lhs: WriteHintLevel, rhs: WriteHintLevel) -> Bool { lhs.rawValue < rhs.rawValue }

    var displayName: String {
        switch self {
        case .pitchName: return appString("Show the note name")
        case .staffRegion: return appString("Show only where on the staff")
        case .checkOnly: return appString("No hints, just check")
        }
    }

    /// The next, lighter level (stays at the lightest).
    var lighter: WriteHintLevel { WriteHintLevel(rawValue: min(rawValue + 1, Self.checkOnly.rawValue)) ?? .checkOnly }
    var heavier: WriteHintLevel { WriteHintLevel(rawValue: max(rawValue - 1, 0)) ?? .pitchName }
}

/// Evidence of what she is playing, shown as words. Never as notes on the staff: she writes those.
nonisolated enum WriteHintModel {
    /// Cents beyond which a note is called a bit sharp or flat.
    static let centsThreshold = 12.0

    /// The words for a heard note, or nil when nothing should be shown. `soundingMidi` is the note
    /// that sounds; the hint speaks in the written pitch the player reads.
    static func hint(
        soundingMidi: Int?, cents: Double, level: WriteHintLevel, transposition: InstrumentTransposition, clef: MusicClef
    ) -> String? {
        guard let soundingMidi, level != .checkOnly else { return nil }
        let written = MusicPitch.fromMidiNumber(transposition.writtenMidiNumber(fromSounding: soundingMidi), preferFlats: true)
        switch level {
        case .pitchName:
            let name = written.displayName
            if cents >= centsThreshold { return appString("I heard something near \(name), a bit sharp.") }
            if cents <= -centsThreshold { return appString("I heard something near \(name), a bit flat.") }
            return appString("I heard \(name).")
        case .staffRegion:
            return regionWords(for: written, clef: clef)
        case .checkOnly:
            return nil
        }
    }

    /// Where the note sits relative to the five lines, without naming it.
    static func regionWords(for pitch: MusicPitch, clef: MusicClef) -> String {
        let y = StaffGeometry.y(for: pitch, clef: clef)
        if y < StaffGeometry.topLineY - 0.25 { return appString("I heard a note above the staff.") }
        if y > StaffGeometry.bottomLineY + 0.25 { return appString("I heard a note below the staff.") }
        if y <= 1 { return appString("I heard a note in the top part of the staff.") }
        if y >= 3 { return appString("I heard a note in the bottom part of the staff.") }
        return appString("I heard a note in the middle of the staff.")
    }

    /// A nudge when the notes heard sit mostly where the other clef would hold them.
    static func clefNudge(heardWrittenMidis: [Int], clef: MusicClef) -> String? {
        guard heardWrittenMidis.count >= 4 else { return nil }
        let pitches = heardWrittenMidis.map { MusicPitch.fromMidiNumber($0, preferFlats: true) }
        let outside = pitches.filter {
            let y = StaffGeometry.y(for: $0, clef: clef)
            return y < -1.5 || y > 5.5
        }.count
        guard Double(outside) / Double(pitches.count) >= 0.6 else { return nil }
        let average = Double(heardWrittenMidis.reduce(0, +)) / Double(heardWrittenMidis.count)
        if clef == .treble, average < 57 { return appString("Most of what you played is low. Try the bass clef.") }
        if clef == .bass, average > 60 { return appString("Most of what you played is high. Try the treble clef.") }
        return nil
    }
}

nonisolated enum WriteCheckItem: Equatable, Sendable {
    /// What she wrote is what she played.
    case match(ScoreNoteID?)
    /// A note in the same place that differs: "you played E but wrote F".
    case differs(written: MusicPitch, playedWrittenMidi: Int, id: ScoreNoteID?)
    /// A note she wrote that was not played.
    case notPlayed(written: MusicPitch, id: ScoreNoteID?)
    /// A note she played that is not written.
    case notWritten(playedWrittenMidi: Int)

    var isMatch: Bool {
        if case .match = self { return true }
        return false
    }
}

/// Compares what she wrote with what she played in her last take. It reports and never changes
/// the score; she fixes it herself.
nonisolated enum WriteChecker {
    /// `heardSoundingMidis` are the notes of the take in time order.
    static func check(
        score: MusicScore, heardSoundingMidis: [Int], transposition: InstrumentTransposition
    ) -> [WriteCheckItem] {
        let written = writtenNotes(in: score)
        let heard = heardSoundingMidis.map { transposition.writtenMidiNumber(fromSounding: $0) }
        // Align the two lists so one missing note does not make every later note look wrong.
        let rows = written.count + 1, columns = heard.count + 1
        var cost = [[Int]](repeating: [Int](repeating: 0, count: columns), count: rows)
        for i in 0..<rows { cost[i][0] = i }
        for j in 0..<columns { cost[0][j] = j }
        for i in 1..<rows {
            for j in 1..<columns {
                let same = written[i - 1].pitch.midiNumber == heard[j - 1] ? 0 : 1
                cost[i][j] = min(cost[i - 1][j - 1] + same, cost[i - 1][j] + 1, cost[i][j - 1] + 1)
            }
        }
        var items: [WriteCheckItem] = []
        var i = written.count, j = heard.count
        while i > 0 || j > 0 {
            if i > 0, j > 0 {
                let same = written[i - 1].pitch.midiNumber == heard[j - 1]
                if cost[i][j] == cost[i - 1][j - 1] + (same ? 0 : 1) {
                    items.append(same ? .match(written[i - 1].id) : .differs(written: written[i - 1].pitch, playedWrittenMidi: heard[j - 1], id: written[i - 1].id))
                    i -= 1; j -= 1
                    continue
                }
            }
            if i > 0, cost[i][j] == cost[i - 1][j] + 1 {
                items.append(.notPlayed(written: written[i - 1].pitch, id: written[i - 1].id))
                i -= 1
            } else {
                items.append(.notWritten(playedWrittenMidi: heard[j - 1]))
                j -= 1
            }
        }
        return items.reversed()
    }

    private struct WrittenNote {
        let pitch: MusicPitch
        let id: ScoreNoteID
    }

    /// Every sounding note of the first part in time order (lower notes first within a chord).
    private static func writtenNotes(in score: MusicScore) -> [WrittenNote] {
        guard let part = score.parts.first else { return [] }
        var result: [(measure: Int, start: Int, midi: Int, note: WrittenNote)] = []
        for (measureIndex, measure) in part.measures.enumerated() {
            for (noteIndex, note) in measure.notes.enumerated() {
                guard let pitch = note.pitch, !note.isGraceNote, !note.isCue else { continue }
                result.append((measureIndex, note.startDivision, pitch.midiNumber, WrittenNote(pitch: pitch, id: ScoreNoteID(partIndex: 0, measureIndex: measureIndex, noteIndex: noteIndex))))
            }
        }
        return result.sorted { ($0.measure, $0.start, $0.midi) < ($1.measure, $1.start, $1.midi) }.map(\.note)
    }

    /// The sentence for one item, or nil for a match.
    static func sentence(for item: WriteCheckItem) -> String? {
        switch item {
        case .match: return nil
        case .differs(let written, let played, _):
            return appString("You played \(MusicNoteName.name(midi: played)) but wrote \(written.displayName).")
        case .notPlayed(let written, _):
            return appString("You wrote \(written.displayName), but it was not played.")
        case .notWritten(let played):
            return appString("You played \(MusicNoteName.name(midi: played)), but it is not written.")
        }
    }

    /// Match count for a quick "5 of 6 notes match".
    static func summary(of items: [WriteCheckItem]) -> String {
        let total = items.filter { if case .notWritten = $0 { return false } else { return true } }.count
        let matches = items.filter(\.isMatch).count
        return appString("\(matches) of \(total) written notes match what you played.")
    }
}
