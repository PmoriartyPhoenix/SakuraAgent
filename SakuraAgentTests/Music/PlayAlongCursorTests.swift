import Testing
import Foundation
@testable import SakuraAgent

struct PlayAlongCursorTests {
    /// 120 bpm, 4/4: measure 0 holds quarters at 0...3, measure 1 starts at quarter 4.
    private func timeline() -> PlaybackTimeline {
        var timeline = PlaybackTimeline()
        timeline.tempoChanges = [TempoChange(quarter: 0, beatsPerMinute: 120)]
        timeline.measureStarts = [PlaybackMeasureStart(measureIndex: 0, startQuarter: 0), PlaybackMeasureStart(measureIndex: 1, startQuarter: 4)]
        timeline.events = (0..<8).map { index in
            PlaybackEvent(
                partIndex: 0, staffNumber: 1, startQuarter: Double(index), durationQuarters: 1, midiNumber: 60, velocity: 80,
                sourceNoteID: ScoreNoteID(partIndex: 0, measureIndex: index / 4, noteIndex: index % 4), isDecoration: false
            )
        }
        timeline.totalQuarters = 8
        return timeline
    }

    @Test func theCursorWaitsAtTheStartDuringTheCountIn() {
        var settings = PlayAlongSettings()
        settings.countInSeconds = 2
        let plan = PlayAlongPlan(timeline: timeline(), settings: settings)
        let cursor = plan.cursor(atElapsed: 1)
        #expect(cursor?.measureIndex == 0)
        #expect(abs(cursor?.quarterOffset ?? 9) < 0.001)
    }

    @Test func theCursorMovesWithTheTempoAndAcrossMeasures() throws {
        var settings = PlayAlongSettings()
        settings.countInSeconds = 2
        let plan = PlayAlongPlan(timeline: timeline(), settings: settings)
        // A quarter is half a second at 120 bpm: 1.5 s after the count-in is 3 quarters in.
        let first = try #require(plan.cursor(atElapsed: 3.5))
        #expect(first.measureIndex == 0)
        #expect(abs(first.quarterOffset - 3) < 0.01)
        let second = try #require(plan.cursor(atElapsed: 4.5))
        #expect(second.measureIndex == 1)
        #expect(abs(second.quarterOffset - 1) < 0.01)
    }

    @Test func slowerPracticeMovesTheCursorMoreSlowly() throws {
        var settings = PlayAlongSettings()
        settings.countInSeconds = 0
        settings.tempoScale = 0.5
        let plan = PlayAlongPlan(timeline: timeline(), settings: settings)
        let cursor = try #require(plan.cursor(atElapsed: 2))
        #expect(abs(cursor.quarterOffset - 2) < 0.01)
    }

    @Test func aTimelineWithoutMeasureStartsHasNoCursor() {
        var bare = timeline()
        bare.measureStarts = []
        #expect(PlayAlongPlan(timeline: bare, settings: PlayAlongSettings()).cursor(atElapsed: 1) == nil)
    }

    @Test func theBuilderRecordsWhereEachMeasureStarts() async throws {
        let editor = ScoreEditor.blank(measureCount: 3)
        let timeline = ScorePlaybackBuilder.build(score: editor.score)
        #expect(timeline.measureStarts.map(\.measureIndex) == [0, 1, 2])
        #expect(timeline.measureStarts.map(\.startQuarter) == [0, 4, 8])
    }

    @Test func countInClicksLandOnEveryBeatEndingAtTheFirstNote() {
        var settings = PlayAlongSettings()
        settings.countInSeconds = 2
        let plan = PlayAlongPlan(timeline: timeline(), settings: settings)
        #expect(plan.countInClickTimes == [0, 0.5, 1.0, 1.5])
    }

    @Test func noClicksWithoutACountInOrInWaitForMe() {
        var none = PlayAlongSettings()
        none.countInSeconds = 0
        #expect(PlayAlongPlan(timeline: timeline(), settings: none).countInClickTimes.isEmpty)
        var waiting = PlayAlongSettings()
        waiting.waitForMe = true
        #expect(PlayAlongPlan(timeline: timeline(), settings: waiting).countInClickTimes.isEmpty)
    }

    @Test func theClickIsShortAndTheAccentIsHigher() {
        let normal = CountInClickSound.samples(sampleRate: 44100, isAccent: false)
        let accent = CountInClickSound.samples(sampleRate: 44100, isAccent: true)
        #expect(normal.count == accent.count)
        #expect(normal.count < 4410)
        #expect(normal != accent)
        #expect(abs(normal.last ?? 1) < 0.05)
    }
}
