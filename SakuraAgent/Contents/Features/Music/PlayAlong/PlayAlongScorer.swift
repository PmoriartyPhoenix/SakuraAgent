import Foundation

/// One note the score expects, with its time already worked out in seconds (tempo scaling and any
/// count-in applied by the caller).
nonisolated struct ExpectedPlayNote: Equatable, Sendable {
    /// Notes starting together (a chord) share a `chordID`.
    let chordID: Int
    let sourceNoteID: ScoreNoteID?
    let measureIndex: Int
    /// The sounding MIDI note expected.
    let midi: Int
    let time: Double
}

/// A note the microphone heard.
nonisolated struct HeardNote: Equatable, Sendable {
    let time: Double
    /// The sounding MIDI note nearest the pitch heard.
    let midi: Int
    /// How far from that note, in cents (0 when it was only checked for, not measured).
    let centsOffset: Double
}

nonisolated enum NoteOutcome: Equatable, Sendable {
    /// Right pitch, on time: drawn blue.
    case hit
    /// A different pitch (or the right one badly out of tune) at about the right time: red, with a ghost note.
    case wrongPitch(heardMidi: Int)
    /// The right pitch, but after the window: red, marked "late", with a ghost note at the time played.
    case late(seconds: Double)
    /// The right pitch, but before the window: red, marked "early".
    case early(seconds: Double)
    /// Nothing near it: red, no ghost note.
    case missed

    var isHit: Bool { self == .hit }
}

nonisolated struct NoteJudgement: Equatable, Sendable {
    let expected: ExpectedPlayNote
    let outcome: NoteOutcome
    /// The note heard that this was matched with, for the ghost note.
    let heard: HeardNote?
}

/// A note she played that nothing in the score asked for at that moment: a red ghost note.
nonisolated struct ExtraNoteJudgement: Equatable, Sendable {
    let heard: HeardNote
    let chordID: Int
}

nonisolated struct ChordJudgement: Equatable, Sendable {
    let chordID: Int
    let notes: [NoteJudgement]
    let extras: [ExtraNoteJudgement]

    var hitCount: Int { notes.filter { $0.outcome.isHit }.count }
    /// Shown on a chord with more than one note: "2 of 3".
    var partialLabel: String? { notes.count > 1 ? appString("\(hitCount) of \(notes.count)") : nil }
    /// A full hit needs every note blue; extra notes do not take the blue away but are still ghosted.
    var isFullHit: Bool { hitCount == notes.count }
}

/// Matches what was heard against what the score expects. Pure: times in, judgements out, so it is
/// testable without sound. Only blue and red exist; a chord's notes are judged one by one.
nonisolated struct PlayAlongScorer: Sendable {
    /// Seconds either side of the written time that still count as on time.
    var timingToleranceSeconds: Double
    /// Cents from the note that still count as the right pitch.
    var pitchToleranceCents: Double
    /// How far outside the on-time window a note can be heard and still be called late or early.
    var lateOrEarlyLimitSeconds = 0.4

    init(profile: InstrumentProfile, timingScale: Double = 1) {
        timingToleranceSeconds = profile.timingToleranceSeconds * timingScale
        pitchToleranceCents = profile.pitchToleranceCents
    }

    init(timingToleranceSeconds: Double, pitchToleranceCents: Double) {
        self.timingToleranceSeconds = timingToleranceSeconds
        self.pitchToleranceCents = pitchToleranceCents
    }

    /// Judges every expected note. `heard` need not be sorted. Each heard note is used at most once.
    func judge(expected: [ExpectedPlayNote], heard: [HeardNote]) -> [ChordJudgement] {
        let chords = Dictionary(grouping: expected, by: \.chordID).values
            .map { $0.sorted { $0.midi < $1.midi } }
            .sorted { ($0.first?.time ?? 0) < ($1.first?.time ?? 0) }
        var used = Set<Int>()
        let heardList = heard.sorted { $0.time < $1.time }
        let reach = timingToleranceSeconds + lateOrEarlyLimitSeconds
        var results: [ChordJudgement] = []

        for chord in chords {
            let time = chord[0].time
            let candidates = heardList.indices.filter { !used.contains($0) && abs(heardList[$0].time - time) <= reach }
            var matched: [Int: (index: Int, outcome: NoteOutcome)] = [:]

            // First pass: the right pitch, nearest in time, so a chord's notes do not steal from each other.
            for (position, note) in chord.enumerated() {
                let best = candidates
                    .filter { !used.contains($0) && heardList[$0].midi == note.midi }
                    .min { abs(heardList[$0].time - time) < abs(heardList[$1].time - time) }
                guard let best else { continue }
                used.insert(best)
                matched[position] = (best, outcomeForRightPitch(heardList[best], expectedTime: time))
            }
            // Second pass: a different pitch at about the right time is the wrong note, not a miss.
            for (position, note) in chord.enumerated() where matched[position] == nil {
                let best = candidates
                    .filter { !used.contains($0) && abs(heardList[$0].time - time) <= timingToleranceSeconds }
                    .min { abs(heardList[$0].midi - note.midi) < abs(heardList[$1].midi - note.midi) }
                guard let best else { continue }
                used.insert(best)
                matched[position] = (best, .wrongPitch(heardMidi: heardList[best].midi))
            }
            let notes = chord.enumerated().map { position, note in
                NoteJudgement(expected: note, outcome: matched[position]?.outcome ?? .missed, heard: matched[position].map { heardList[$0.index] })
            }
            // Whatever else sounded inside the on-time window is an extra note.
            let extraIndices = candidates.filter { !used.contains($0) && abs(heardList[$0].time - time) <= timingToleranceSeconds }
            extraIndices.forEach { used.insert($0) }
            results.append(ChordJudgement(
                chordID: chord[0].chordID, notes: notes,
                extras: extraIndices.map { ExtraNoteJudgement(heard: heardList[$0], chordID: chord[0].chordID) }
            ))
        }
        return results
    }

    private func outcomeForRightPitch(_ heard: HeardNote, expectedTime: Double) -> NoteOutcome {
        let offset = heard.time - expectedTime
        if abs(offset) <= timingToleranceSeconds {
            // Near the edge of the range the nearest note can still be a little too far from the true pitch.
            return abs(heard.centsOffset) <= pitchToleranceCents ? .hit : .wrongPitch(heardMidi: heard.midi)
        }
        return offset > 0 ? .late(seconds: offset) : .early(seconds: -offset)
    }
}

/// How the run went: the numbers behind the end screen. The judgement is never made by a language model.
nonisolated struct PlayAlongSummary: Equatable, Sendable {
    let totalNotes: Int
    let hitNotes: Int
    let lateNotes: Int
    let earlyNotes: Int
    let wrongNotes: Int
    let missedNotes: Int
    let extraNotes: Int
    /// Measures (indices) scoring under `retryBelow`, worst first.
    let measuresToRetry: [Int]

    /// 0...1; a chord counts note by note, so two of three right earns two thirds.
    var accuracy: Double { totalNotes == 0 ? 0 : Double(hitNotes) / Double(totalNotes) }

    static let retryBelow = 0.8

    init(chords: [ChordJudgement]) {
        let notes = chords.flatMap(\.notes)
        totalNotes = notes.count
        hitNotes = notes.filter { $0.outcome.isHit }.count
        lateNotes = notes.filter { if case .late = $0.outcome { return true } else { return false } }.count
        earlyNotes = notes.filter { if case .early = $0.outcome { return true } else { return false } }.count
        wrongNotes = notes.filter { if case .wrongPitch = $0.outcome { return true } else { return false } }.count
        missedNotes = notes.filter { $0.outcome == .missed }.count
        extraNotes = chords.flatMap(\.extras).count
        let byMeasure = Dictionary(grouping: notes, by: { $0.expected.measureIndex })
        let scored = byMeasure.map { measure, items in (measure, Double(items.filter { $0.outcome.isHit }.count) / Double(items.count)) }
        measuresToRetry = scored.filter { $0.1 < Self.retryBelow }.sorted { ($0.1, $0.0) < ($1.1, $1.0) }.map(\.0)
    }
}
