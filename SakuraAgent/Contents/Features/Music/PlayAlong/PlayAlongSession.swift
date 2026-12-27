import Foundation

enum PlayAlongPhase: Equatable {
    case idle
    /// Counting in; the first note comes when the count reaches zero.
    case countIn
    case playing
    case finished
}

/// The color of a notehead in Play Along. Only blue and red are used.
enum PlayAlongColor: Equatable {
    case blue
    case red
}

/// Runs one Play Along: it keeps the clock (from the sound itself, so it never drifts from what the
/// microphone hears), collects the notes she plays, and judges them against the score as the cursor
/// moves. The Pitch Meter beside it follows the expected note. It does not decide anything about her
/// playing beyond the blue and red of `PlayAlongScorer`.
@MainActor
@Observable
final class PlayAlongSession {
    private(set) var phase = PlayAlongPhase.idle
    /// Seconds since Listen was pressed (negative during the count-in is not used; see `countInRemaining`).
    private(set) var elapsed = 0.0
    private(set) var plan: PlayAlongPlan?
    /// Judged chords so far: settled ones plus provisional hits and wrong notes for the notes being played now.
    private(set) var judgements: [ChordJudgement] = []
    private(set) var summary: PlayAlongSummary?
    private(set) var waitCursor: WaitForMeCursor?

    let listening: MusicListeningSession
    private let timeline: PlaybackTimeline
    private var scorer: PlayAlongScorer
    private var collector: HeardNoteCollector
    private var heard: [HeardNote] = []
    private var settled: [ChordJudgement] = []
    private var startTime: Double?
    private var settings = PlayAlongSettings()
    private var clicksSounded = 0
    /// Plays one count-in click; the app supplies the speaker, tests supply a counter.
    var playClick: (_ isAccent: Bool) -> Void = { _ in }
    /// The moving line on the page.
    private(set) var cursor: ScoreCursor?

    init(timeline: PlaybackTimeline, listening: MusicListeningSession) {
        self.timeline = timeline
        self.listening = listening
        scorer = PlayAlongScorer(profile: listening.activeProfile)
        collector = HeardNoteCollector(profile: listening.activeProfile)
        listening.onFrame = { [weak self] frame, time in self?.receive(frame: frame, time: time) }
    }

    /// Whole seconds left in the count-in, for the display.
    var countInRemaining: Double { max(0, (plan?.settings.countInSeconds ?? 0) - elapsed) }

    /// The color for a written note, if it has been judged.
    func color(for id: ScoreNoteID) -> PlayAlongColor? {
        for chord in judgements {
            if let note = chord.notes.first(where: { $0.expected.sourceNoteID == id }) { return note.outcome.isHit ? .blue : .red }
        }
        return nil
    }


    /// The notes she played that are shown as ghosts.
    var ghostNotes: [HeardNote] {
        judgements.flatMap { chord in
            chord.notes.compactMap { $0.outcome.isHit || $0.outcome == .missed ? nil : $0.heard } + chord.extras.map(\.heard)
        }
    }

    /// How each judged written note is drawn; the notes about to be played are marked as selected.
    var noteHighlights: [ScoreNoteID: NoteHighlight] {
        var result: [ScoreNoteID: NoteHighlight] = [:]
        if phase == .playing || phase == .countIn, let plan {
            let upcoming = waitCursor?.currentChord ?? plan.nextNotes(atOrAfter: elapsed - scorer.timingToleranceSeconds)
            for note in upcoming { if let id = note.sourceNoteID { result[id] = .selected } }
        }
        for chord in judgements {
            for note in chord.notes {
                guard let id = note.expected.sourceNoteID else { continue }
                switch note.outcome {
                case .hit: result[id] = .hit
                case .late, .early: result[id] = .late
                case .wrongPitch, .missed:
                    // A note still waiting for its window to close is not shown as missed yet.
                    if note.outcome != .missed || phase == .finished || isSettled(chord.chordID) { result[id] = .missed }
                }
            }
        }
        return result
    }

    /// Ghost notes for the canvas: where she played instead of (or as well as) the written note.
    var ghostPlacements: [(ghost: GhostNote, expectedMidi: Int)] {
        var placements: [(ghost: GhostNote, expectedMidi: Int)] = []
        for chord in judgements {
            for note in chord.notes {
                guard let id = note.expected.sourceNoteID, let heard = note.heard else { continue }
                let label: String?
                switch note.outcome {
                case .hit, .missed: continue
                case .late: label = appString("late")
                case .early: label = appString("early")
                case .wrongPitch: label = nil
                }
                placements.append((GhostNote(noteID: id, semitonesFromExpected: heard.midi - note.expected.midi, timingLabel: label), note.expected.midi))
            }
            if let anchor = chord.notes.first(where: { $0.expected.sourceNoteID != nil }), let id = anchor.expected.sourceNoteID {
                for extra in chord.extras {
                    placements.append((GhostNote(noteID: id, semitonesFromExpected: extra.heard.midi - anchor.expected.midi, timingLabel: nil), anchor.expected.midi))
                }
            }
        }
        return placements
    }

    private func isSettled(_ chordID: Int) -> Bool { settled.contains { $0.chordID == chordID } }

    /// Starts a run. The first call after Listen sets the clock to the next frame of sound.
    func begin(settings: PlayAlongSettings) {
        self.settings = settings
        let newPlan = PlayAlongPlan(timeline: timeline, settings: settings)
        plan = newPlan
        scorer = PlayAlongScorer(profile: listening.activeProfile)
        collector = HeardNoteCollector(profile: listening.activeProfile)
        collector.referenceA4Hz = listening.referenceA4Hz
        heard = []
        settled = []
        judgements = []
        summary = nil
        startTime = listening.audioSeconds
        elapsed = 0
        waitCursor = settings.waitForMe ? WaitForMeCursor(plan: newPlan) : nil
        phase = settings.countInSeconds > 0 && !settings.waitForMe ? .countIn : .playing
        listening.expectedSoundingMidi = nil
        clicksSounded = 0
        cursor = newPlan.cursor(atElapsed: 0)
        listening.start()
    }

    func stop() {
        guard phase != .idle else { return }
        finish()
    }

    private func receive(frame: AnalysisFrame, time: Double) {
        guard phase == .countIn || phase == .playing, let plan else { return }
        let start = startTime ?? time
        startTime = start
        elapsed = time - start
        if phase == .countIn, elapsed >= plan.settings.countInSeconds { phase = .playing }
        let clicks = plan.countInClickTimes
        while clicksSounded < clicks.count, clicks[clicksSounded] <= elapsed {
            playClick(clicksSounded == 0)
            clicksSounded += 1
        }
        if waitCursor == nil { cursor = plan.cursor(atElapsed: elapsed) }

        if var cursor = waitCursor {
            let notes = collector.collect(frame: frame, expected: cursor.currentChord.map(\.midi))
            for note in notes { cursor.hear(midi: note.midi) }
            waitCursor = cursor
            listening.expectedSoundingMidi = cursor.currentChord.count == 1 ? cursor.currentChord[0].midi : nil
            if cursor.isFinished { finish() }
            return
        }

        let around = plan.notes.filter { abs($0.time - elapsed) <= 0.5 }.map(\.midi)
        heard.append(contentsOf: collector.collect(frame: frame, expected: Array(Set(around))))
        listening.expectedSoundingMidi = nextExpectedMidi(plan: plan)
        refreshJudgements(plan: plan)
        if elapsed > plan.durationSeconds + scorer.timingToleranceSeconds + scorer.lateOrEarlyLimitSeconds { finish() }
    }

    /// The single note at the cursor, for the Pitch Meter; a chord leaves the meter measuring the nearest note.
    private func nextExpectedMidi(plan: PlayAlongPlan) -> Int? {
        let upcoming = plan.nextNotes(atOrAfter: elapsed - scorer.timingToleranceSeconds)
        return upcoming.count == 1 && elapsed >= plan.settings.countInSeconds - 1 ? upcoming[0].midi : nil
    }

    /// Chords whose window has closed are settled for good; the open ones show provisional blue and ghosts.
    private func refreshJudgements(plan: PlayAlongPlan) {
        let settledIDs = Set(settled.map(\.chordID))
        let reach = scorer.timingToleranceSeconds + scorer.lateOrEarlyLimitSeconds
        let open = plan.notes.filter { !settledIDs.contains($0.chordID) && $0.time - reach <= elapsed }
        let result = scorer.judge(expected: open, heard: heard)
        var provisional: [ChordJudgement] = []
        for chord in result {
            let time = chord.notes.first?.expected.time ?? 0
            if time + reach < elapsed {
                settled.append(chord)
                let used = chord.notes.compactMap(\.heard) + chord.extras.map(\.heard)
                heard.removeAll { note in used.contains(note) }
            } else {
                provisional.append(ChordJudgement(
                    chordID: chord.chordID, notes: chord.notes.filter { $0.outcome != .missed }, extras: chord.extras
                ))
            }
        }
        judgements = settled + provisional.filter { !$0.notes.isEmpty || !$0.extras.isEmpty }
    }

    private func finish() {
        if let plan, waitCursor == nil {
            refreshJudgements(plan: plan)
            // Everything still open is now settled, so notes never reached are misses.
            let settledIDs = Set(settled.map(\.chordID))
            let rest = scorer.judge(expected: plan.notes.filter { !settledIDs.contains($0.chordID) }, heard: heard)
            settled.append(contentsOf: rest)
            judgements = settled
            summary = PlayAlongSummary(chords: settled)
        } else if let plan, let cursor = waitCursor {
            // Wait for me has no timing: a chord counts when she played all of it; skipped ones are misses.
            let passed = cursor.completedChordIDs
            let chords = Dictionary(grouping: plan.notes, by: \.chordID).map { id, notes in
                ChordJudgement(
                    chordID: id,
                    notes: notes.map { NoteJudgement(expected: $0, outcome: passed.contains(id) ? .hit : .missed, heard: nil) },
                    extras: []
                )
            }.sorted { ($0.notes.first?.expected.time ?? 0) < ($1.notes.first?.expected.time ?? 0) }
            judgements = chords
            summary = PlayAlongSummary(chords: chords)
        }
        listening.expectedSoundingMidi = nil
        phase = .finished
        listening.stop()
    }
}
