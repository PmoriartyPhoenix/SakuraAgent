import Testing
import Foundation
@testable import SakuraAgent

struct ScorePlayerTests {
    private func timeline() throws -> PlaybackTimeline {
        var editor = ScoreEditor.blank(measureCount: 1)
        _ = try editor.place(.note(.quarter, dots: 0), pitch: MusicPitch(step: .c, octave: 4), measure: 0, staff: 1, startDivision: 0).get()
        _ = try editor.place(.note(.quarter, dots: 0), pitch: MusicPitch(step: .d, octave: 4), measure: 0, staff: 1, startDivision: 4).get()
        var timeline = ScorePlaybackBuilder.build(score: editor.score)
        timeline.tempoChanges = [TempoChange(quarter: 0, beatsPerMinute: 120)]
        return timeline
    }

    @Test func eachNoteStartsAndStopsAtItsTime() throws {
        let steps = PlaybackSchedule.steps(timeline: try timeline())
        #expect(steps.count == 4)
        #expect(steps.first == PlaybackStep(seconds: 0, midiNumber: 60, velocity: steps[0].velocity, isNoteOn: true))
        let off = steps.first { !$0.isNoteOn && $0.midiNumber == 60 }
        #expect(off?.seconds == 0.5)
        #expect(steps.first { $0.isNoteOn && $0.midiNumber == 62 }?.seconds == 0.5)
    }

    @Test func aNoteStopsBeforeTheNextOneStartsAtTheSameMoment() throws {
        let steps = PlaybackSchedule.steps(timeline: try timeline())
        let atHalf = steps.filter { $0.seconds == 0.5 }
        #expect(atHalf.first?.isNoteOn == false)
        #expect(atHalf.last?.isNoteOn == true)
    }

    @Test func slowerTempoStretchesTheSchedule() throws {
        let steps = PlaybackSchedule.steps(timeline: try timeline(), tempoScale: 0.5)
        #expect(steps.first { $0.isNoteOn && $0.midiNumber == 62 }?.seconds == 1.0)
    }

    @Test func aScoreWithOnlyRestsHasNoSteps() {
        let timeline = ScorePlaybackBuilder.build(score: ScoreEditor.blank().score)
        #expect(PlaybackSchedule.steps(timeline: timeline).isEmpty)
    }
}
