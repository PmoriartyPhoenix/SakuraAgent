import Testing
import Foundation
@testable import SakuraAgent

struct PlayAlongTests {
    private func note(_ midi: Int, _ time: Double, chord: Int = 0, measure: Int = 0) -> ExpectedPlayNote {
        ExpectedPlayNote(chordID: chord, sourceNoteID: nil, measureIndex: measure, midi: midi, time: time)
    }

    private func heard(_ midi: Int, _ time: Double, cents: Double = 0) -> HeardNote {
        HeardNote(time: time, midi: midi, centsOffset: cents)
    }

    private let scorer = PlayAlongScorer(timingToleranceSeconds: 0.1, pitchToleranceCents: 35)

    // MARK: Scorer

    @Test func theRightNoteOnTimeIsBlue() {
        let result = scorer.judge(expected: [note(60, 1)], heard: [heard(60, 1.05, cents: 10)])
        #expect(result[0].notes[0].outcome == .hit)
    }

    @Test func aWrongNoteIsRedWithAGhostAtWhatWasPlayed() {
        let result = scorer.judge(expected: [note(60, 1)], heard: [heard(62, 1.02)])
        #expect(result[0].notes[0].outcome == .wrongPitch(heardMidi: 62))
        #expect(result[0].notes[0].heard?.midi == 62)
    }

    @Test func aLateNoteIsRedAndMarkedLate() {
        let result = scorer.judge(expected: [note(60, 1)], heard: [heard(60, 1.25)])
        guard case .late(let seconds) = result[0].notes[0].outcome else { Issue.record("expected late"); return }
        #expect(abs(seconds - 0.25) < 1e-9)
    }

    @Test func anEarlyNoteIsRedAndMarkedEarly() {
        let result = scorer.judge(expected: [note(60, 1)], heard: [heard(60, 0.7)])
        guard case .early(let seconds) = result[0].notes[0].outcome else { Issue.record("expected early"); return }
        #expect(abs(seconds - 0.3) < 1e-9)
    }

    @Test func nothingNearIsAMissWithNoGhost() {
        let result = scorer.judge(expected: [note(60, 1)], heard: [heard(60, 3)])
        #expect(result[0].notes[0].outcome == .missed)
        #expect(result[0].notes[0].heard == nil)
    }

    @Test func aRightNoteTooFarOutOfTuneIsNotBlue() {
        let result = scorer.judge(expected: [note(60, 1)], heard: [heard(60, 1, cents: 45)])
        #expect(result[0].notes[0].outcome == .wrongPitch(heardMidi: 60))
    }

    @Test func aChordGetsPartialCredit() {
        let expected = [note(60, 1), note(64, 1), note(67, 1)]
        let result = scorer.judge(expected: expected, heard: [heard(60, 1), heard(67, 1.01)])
        #expect(result[0].hitCount == 2)
        #expect(result[0].partialLabel != nil)
        #expect(!result[0].isFullHit)
    }

    @Test func aWholeChordIsAFullHitAndASingleNoteHasNoLabel() {
        let chord = scorer.judge(expected: [note(60, 1), note(64, 1)], heard: [heard(60, 1), heard(64, 1)])
        #expect(chord[0].isFullHit)
        let single = scorer.judge(expected: [note(60, 1)], heard: [heard(60, 1)])
        #expect(single[0].partialLabel == nil)
    }

    @Test func anExtraNoteInAChordIsGhostedButKeepsTheBlue() {
        let result = scorer.judge(expected: [note(60, 1), note(64, 1)], heard: [heard(60, 1), heard(64, 1), heard(66, 1.02)])
        #expect(result[0].isFullHit)
        #expect(result[0].extras.map(\.heard.midi) == [66])
    }

    @Test func eachHeardNoteIsUsedOnlyOnce() {
        let expected = [note(60, 1, chord: 0), note(60, 1.3, chord: 1)]
        let result = scorer.judge(expected: expected, heard: [heard(60, 1.0)])
        #expect(result[0].notes[0].outcome == .hit)
        #expect(result[1].notes[0].outcome == .missed)
    }

    @Test func aProfileSetsTheTolerances() {
        let piano = PlayAlongScorer(profile: .piano)
        #expect(piano.timingToleranceSeconds == InstrumentProfile.piano.timingToleranceSeconds)
        let slower = PlayAlongScorer(profile: .piano, timingScale: 2)
        #expect(slower.timingToleranceSeconds == InstrumentProfile.piano.timingToleranceSeconds * 2)
    }

    // MARK: Summary

    @Test func theSummaryCountsEachKindAndFindsMeasuresToRetry() {
        let expected = [note(60, 1, chord: 0, measure: 0), note(62, 2, chord: 1, measure: 1), note(64, 3, chord: 2, measure: 1), note(65, 4, chord: 3, measure: 1)]
        let result = scorer.judge(expected: expected, heard: [heard(60, 1), heard(63, 2), heard(64, 3.3), heard(70, 3.01)])
        let summary = PlayAlongSummary(chords: result)
        #expect(summary.totalNotes == 4)
        #expect(summary.hitNotes == 1)
        #expect(summary.wrongNotes == 1)
        #expect(summary.lateNotes == 1)
        #expect(summary.missedNotes == 1)
        #expect(summary.measuresToRetry == [1])
        #expect(abs(summary.accuracy - 0.25) < 1e-9)
    }

    @Test func anEmptyRunHasNoAccuracy() {
        #expect(PlayAlongSummary(chords: []).accuracy == 0)
    }

    // MARK: Plan

    private func timeline() -> PlaybackTimeline {
        func event(_ midi: Int, _ start: Double, staff: Int = 1, measure: Int, decoration: Bool = false) -> PlaybackEvent {
            PlaybackEvent(
                partIndex: 0, staffNumber: staff, startQuarter: start, durationQuarters: 1, midiNumber: midi, velocity: 80,
                sourceNoteID: ScoreNoteID(partIndex: 0, measureIndex: measure, noteIndex: 0), isDecoration: decoration
            )
        }
        var timeline = PlaybackTimeline()
        timeline.tempoChanges = [TempoChange(quarter: 0, beatsPerMinute: 120)]
        timeline.events = [
            event(60, 0, measure: 0), event(48, 0, staff: 2, measure: 0), event(62, 1, measure: 0), event(61, 1.5, measure: 0, decoration: true),
            event(64, 2, measure: 1), event(65, 3, measure: 1), event(67, 4, measure: 2)
        ]
        timeline.totalQuarters = 5
        return timeline
    }

    @Test func thePlanPutsNotesInSecondsAfterTheCountIn() {
        var settings = PlayAlongSettings()
        settings.countInSeconds = 2
        let plan = PlayAlongPlan(timeline: timeline(), settings: settings)
        #expect(plan.notes.count == 6)
        #expect(plan.notes.first?.time == 2)
        // 120 bpm: a quarter is half a second.
        #expect(plan.notes.contains { $0.midi == 62 && abs($0.time - 2.5) < 1e-9 })
        #expect(!plan.notes.contains { $0.midi == 61 })
    }

    @Test func notesStartingTogetherShareAChord() {
        let plan = PlayAlongPlan(timeline: timeline(), settings: PlayAlongSettings())
        let firstChord = plan.notes.filter { $0.time == plan.notes[0].time }
        #expect(Set(firstChord.map(\.chordID)).count == 1)
        #expect(firstChord.count == 2)
    }

    @Test func slowingTheTempoStretchesTheTimes() {
        var settings = PlayAlongSettings()
        settings.countInSeconds = 0
        settings.tempoScale = 0.5
        let plan = PlayAlongPlan(timeline: timeline(), settings: settings)
        #expect(plan.notes.contains { $0.midi == 62 && abs($0.time - 1.0) < 1e-9 })
    }

    @Test func oneStaffAndALoopNarrowThePlan() {
        var settings = PlayAlongSettings()
        settings.staff = .staff(2)
        #expect(PlayAlongPlan(timeline: timeline(), settings: settings).notes.map(\.midi) == [48])
        var loop = PlayAlongSettings()
        loop.countInSeconds = 1
        loop.loopMeasures = 1...1
        let plan = PlayAlongPlan(timeline: timeline(), settings: loop)
        #expect(plan.notes.map(\.midi) == [64, 65])
        #expect(plan.notes.first?.time == 1)
    }

    @Test func theTempoScaleIsKeptInRange() {
        var settings = PlayAlongSettings()
        settings.tempoScale = 9
        #expect(settings.tempoScale == 2)
        settings.tempoScale = 0
        #expect(settings.tempoScale == 0.25)
    }

    @Test func nextNotesAreTheChordAtOrAfterATime() {
        let plan = PlayAlongPlan(timeline: timeline(), settings: PlayAlongSettings())
        #expect(plan.nextNotes(atOrAfter: 0).count == 2)
        #expect(plan.nextNotes(atOrAfter: 100).isEmpty)
    }

    // MARK: Wait for me

    @Test func theCursorWaitsForTheWholeChord() {
        var cursor = WaitForMeCursor(plan: PlayAlongPlan(timeline: timeline(), settings: PlayAlongSettings()))
        #expect(cursor.currentChord.count == 2)
        #expect(cursor.hear(midi: 60) == false)
        #expect(cursor.hear(midi: 99) == false)
        #expect(cursor.hear(midi: 48) == true)
        #expect(cursor.currentChord.map(\.midi) == [62])
        cursor.skip()
        #expect(cursor.chordIndex == 2)
    }

    @Test func theCursorFinishesAtTheEnd() {
        var cursor = WaitForMeCursor(plan: PlayAlongPlan(timeline: timeline(), settings: PlayAlongSettings()))
        for _ in 0..<10 { cursor.skip() }
        #expect(cursor.isFinished)
        #expect(cursor.currentChord.isEmpty)
        #expect(cursor.hear(midi: 60) == false)
    }

    // MARK: Heard notes

    @Test func aClarinetNoteIsHeardOnceItsPitchSettles() {
        var collector = HeardNoteCollector(profile: .bFlatClarinet)
        let tone = SyntheticAudio.tone(midis: [70.0], seconds: 1, amplitude: 0.4, harmonics: 4, oddOnly: true)
        var analyzer = AudioAnalyzer(profile: .bFlatClarinet, sampleRate: 44100)!
        let notes = analyzer.append(tone).flatMap { collector.collect(frame: $0, expected: []) }
        #expect(notes.count == 1)
        #expect(notes.first?.midi == 70)
    }

    @Test func aPianoChordIsHeardAsItsExpectedNotes() {
        var collector = HeardNoteCollector(profile: .piano)
        let chord = SyntheticAudio.silence(seconds: 0.5) + SyntheticAudio.tone(midis: [60.0, 64.0, 67.0], seconds: 1, amplitude: 0.2, harmonics: 3)
        var analyzer = AudioAnalyzer(profile: .piano, sampleRate: 44100)!
        let notes = analyzer.append(chord).flatMap { collector.collect(frame: $0, expected: [60, 64, 67]) }
        #expect(Set(notes.map(\.midi)).isSuperset(of: [60, 64, 67]))
    }
}
