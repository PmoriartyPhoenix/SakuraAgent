import Foundation

/// One thing in a recognized score that deserves a second look.
nonisolated struct ScoreRecognitionIssue: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        /// A voice's notes add up to `found` divisions but the time signature allows `expected`.
        case durationMismatch(staff: Int, voice: Int, found: Int, expected: Int)
        /// A note the instrument cannot play (the sounding MIDI number is outside its range).
        case outOfRange(soundingMidi: Int)
        /// No clef was found for this staff.
        case missingClef(staff: Int)
    }

    /// The measure's printed number.
    let measureNumber: String
    /// Zero-based position of the measure in its part.
    let measureIndex: Int
    let kind: Kind
}

/// Checks a scanned score for the usual recognition mistakes, so the correction screen can say
/// "3 measures need a look". It only flags; it never changes the score.
nonisolated enum ScoreRecognitionValidator {
    static func issues(in score: MusicScore, instrument: InstrumentProfile = .piano) -> [ScoreRecognitionIssue] {
        var found: [ScoreRecognitionIssue] = []
        for part in score.parts {
            for (index, measure) in part.measures.enumerated() {
                found += durationIssues(in: measure, index: index)
                found += rangeIssues(in: measure, index: index, part: part, instrument: instrument)
                found += clefIssues(in: measure, index: index, staffCount: part.staffCount)
            }
        }
        return found
    }

    /// The measures to look at, in order, without repeats.
    static func measuresNeedingALook(_ issues: [ScoreRecognitionIssue]) -> [Int] {
        Array(Set(issues.map(\.measureIndex))).sorted()
    }

    private static func durationIssues(in measure: MusicMeasure, index: Int) -> [ScoreRecognitionIssue] {
        // A multi-measure rest or a measure-repeat sign carries no notes to add up.
        if measure.multipleRestCount != nil || measure.measureRepeatSlashes > 0 { return [] }
        let expected = measure.fullMeasureDivisions
        guard expected > 0 else { return [] }
        var totals: [Pair: Int] = [:]
        for note in measure.notes where !note.isChordMember && !note.isGraceNote && !note.isCue {
            totals[Pair(staff: note.staffNumber, voice: note.voice), default: 0] += note.durationDivisions
        }
        var issues: [ScoreRecognitionIssue] = []
        for (pair, total) in totals.sorted(by: { ($0.key.staff, $0.key.voice) < ($1.key.staff, $1.key.voice) }) {
            // The first measure may be a pickup, which is allowed to be shorter, never longer.
            let isPickup = index == 0 && total < expected
            if total != expected && !isPickup {
                issues.append(ScoreRecognitionIssue(
                    measureNumber: measure.number, measureIndex: index,
                    kind: .durationMismatch(staff: pair.staff, voice: pair.voice, found: total, expected: expected)
                ))
            }
        }
        return issues
    }

    private struct Pair: Hashable { let staff: Int; let voice: Int }

    private static func rangeIssues(in measure: MusicMeasure, index: Int, part: MusicPart, instrument: InstrumentProfile) -> [ScoreRecognitionIssue] {
        var seen = Set<Int>()
        var issues: [ScoreRecognitionIssue] = []
        for note in measure.notes {
            guard let pitch = note.pitch, !note.isCue else { continue }
            let midi = part.soundingMidiNumber(forWritten: pitch) + 12 * note.writtenOctaveOffset
            if !instrument.containsSounding(midi: midi), seen.insert(midi).inserted {
                issues.append(ScoreRecognitionIssue(measureNumber: measure.number, measureIndex: index, kind: .outOfRange(soundingMidi: midi)))
            }
        }
        return issues
    }

    private static func clefIssues(in measure: MusicMeasure, index: Int, staffCount: Int) -> [ScoreRecognitionIssue] {
        (1...max(staffCount, 1)).compactMap { staff in
            measure.clefsByStaff[staff] == nil
                ? ScoreRecognitionIssue(measureNumber: measure.number, measureIndex: index, kind: .missingClef(staff: staff))
                : nil
        }
    }
}
