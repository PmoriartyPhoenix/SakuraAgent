import Testing
import Foundation
@testable import SakuraAgent

private final class ScriptedSource: AudioSampleSource, @unchecked Sendable {
    let samples: [Float]
    init(samples: [Float]) { self.samples = samples }
    func start() async throws -> (sampleRate: Double, samples: AsyncStream<[Float]>) {
        let all = samples
        let stream = AsyncStream<[Float]> { continuation in
            var index = 0
            while index < all.count {
                continuation.yield(Array(all[index..<min(index + 1024, all.count)]))
                index += 1024
            }
            continuation.finish()
        }
        return (44100, stream)
    }
    func stop() {}
}

@MainActor
struct PlayAlongSessionTests {
    /// Two clarinet notes at 120 bpm: written 70 at the start and 72 a quarter later.
    private func timeline() -> PlaybackTimeline {
        func event(_ midi: Int, _ start: Double, note: Int) -> PlaybackEvent {
            PlaybackEvent(
                partIndex: 0, staffNumber: 1, startQuarter: start, durationQuarters: 1, midiNumber: midi, velocity: 80,
                sourceNoteID: ScoreNoteID(partIndex: 0, measureIndex: 0, noteIndex: note), isDecoration: false
            )
        }
        var timeline = PlaybackTimeline()
        timeline.tempoChanges = [TempoChange(quarter: 0, beatsPerMinute: 120)]
        timeline.events = [event(70, 0, note: 0), event(72, 1, note: 1)]
        timeline.totalQuarters = 2
        return timeline
    }

    private func makeSession(audio: [Float]) -> PlayAlongSession {
        let listening = MusicListeningSession(source: ScriptedSource(samples: audio), tuning: .playAlong)
        listening.choice = .clarinet
        return PlayAlongSession(timeline: timeline(), listening: listening)
    }

    private func clarinetNote(_ midi: Double) -> [Float] {
        SyntheticAudio.tone(midis: [midi], seconds: 0.5, amplitude: 0.4, harmonics: 4, oddOnly: true)
    }

    @Test func playingTheRightNotesOnTimeEarnsBlue() async {
        let audio = SyntheticAudio.silence(seconds: 0.5) + clarinetNote(70) + clarinetNote(72) + SyntheticAudio.silence(seconds: 1.5)
        let session = makeSession(audio: audio)
        var settings = PlayAlongSettings()
        settings.countInSeconds = 0.5
        session.begin(settings: settings)
        await session.listening.waitUntilFinished()
        session.stop()
        #expect(session.phase == .finished)
        #expect(session.summary?.totalNotes == 2)
        #expect(session.summary?.hitNotes == 2)
        #expect(session.color(for: ScoreNoteID(partIndex: 0, measureIndex: 0, noteIndex: 0)) == .blue)
    }

    @Test func aWrongNoteIsRedWithAGhost() async {
        let audio = SyntheticAudio.silence(seconds: 0.5) + clarinetNote(70) + clarinetNote(74) + SyntheticAudio.silence(seconds: 1.5)
        let session = makeSession(audio: audio)
        var settings = PlayAlongSettings()
        settings.countInSeconds = 0.5
        session.begin(settings: settings)
        await session.listening.waitUntilFinished()
        session.stop()
        #expect(session.color(for: ScoreNoteID(partIndex: 0, measureIndex: 0, noteIndex: 1)) == .red)
        #expect(session.ghostNotes.contains { $0.midi == 74 })
    }

    @Test func silenceMissesEveryNote() async {
        let session = makeSession(audio: SyntheticAudio.silence(seconds: 3))
        session.begin(settings: PlayAlongSettings())
        await session.listening.waitUntilFinished()
        session.stop()
        #expect(session.summary?.missedNotes == 2)
        #expect(session.summary?.accuracy == 0)
    }

    @Test func waitForMeMovesOnWhenTheNoteIsPlayed() async {
        let audio = SyntheticAudio.silence(seconds: 0.3) + clarinetNote(70) + SyntheticAudio.silence(seconds: 0.3) + clarinetNote(72) + SyntheticAudio.silence(seconds: 0.5)
        let session = makeSession(audio: audio)
        var settings = PlayAlongSettings()
        settings.waitForMe = true
        session.begin(settings: settings)
        await session.listening.waitUntilFinished()
        session.stop()
        #expect(session.summary?.hitNotes == 2)
    }

    @Test func waitForMeCountsASkippedChordAsAMiss() {
        let plan = PlayAlongPlan(timeline: timeline(), settings: PlayAlongSettings())
        var cursor = WaitForMeCursor(plan: plan)
        cursor.skip()
        cursor.hear(midi: 72)
        #expect(cursor.completedChordIDs.count == 1)
        #expect(cursor.isFinished)
    }

    @Test func aRunBeginsInTheCountIn() {
        let session = makeSession(audio: [])
        var settings = PlayAlongSettings()
        settings.countInSeconds = 3
        session.begin(settings: settings)
        #expect(session.phase == .countIn)
        #expect(session.countInRemaining == 3)
        session.stop()
        #expect(session.phase == .finished)
    }

    @Test func theCanvasGetsHighlightsAndGhostsForWhatWasJudged() async {
        let audio = SyntheticAudio.silence(seconds: 0.5) + clarinetNote(70) + clarinetNote(74) + SyntheticAudio.silence(seconds: 1.5)
        let session = makeSession(audio: audio)
        var settings = PlayAlongSettings()
        settings.countInSeconds = 0.5
        session.begin(settings: settings)
        await session.listening.waitUntilFinished()
        session.stop()
        let highlights = session.noteHighlights
        #expect(highlights[ScoreNoteID(partIndex: 0, measureIndex: 0, noteIndex: 0)] == .hit)
        #expect(highlights[ScoreNoteID(partIndex: 0, measureIndex: 0, noteIndex: 1)] == .missed)
        #expect(session.ghostPlacements.contains { $0.ghost.semitonesFromExpected == 2 && $0.expectedMidi == 72 })
    }

    @Test func aGhostSitsTheRightNumberOfStaffStepsAway() {
        // C up to D is one step (half a staff space); C up to E-flat is still two steps up the staff.
        #expect(GhostNote.staffSpacesUp(from: 60, semitones: 2) == 0.5)
        #expect(GhostNote.staffSpacesUp(from: 60, semitones: 4) == 1.0)
        #expect(GhostNote.staffSpacesUp(from: 60, semitones: 12) == 3.5)
        #expect(GhostNote.staffSpacesUp(from: 60, semitones: -1) == -0.5)
        #expect(GhostNote.staffSpacesUp(from: 60, semitones: 0) == 0)
    }

    @Test func theCountInClicksAreSoundedAsTheClockPasses() async {
        let audio = SyntheticAudio.silence(seconds: 2)
        let session = makeSession(audio: audio)
        var clicks: [Bool] = []
        session.playClick = { clicks.append($0) }
        var settings = PlayAlongSettings()
        settings.countInSeconds = 1
        session.begin(settings: settings)
        await session.listening.waitUntilFinished()
        session.stop()
        // 120 bpm: clicks at 0 and 0.5 seconds, the first one accented.
        #expect(clicks == [true, false])
    }
}
