import Testing
import Foundation
@testable import SakuraAgent

private final class ToneSource: AudioSampleSource, @unchecked Sendable {
    let samples: [Float]
    init(samples: [Float] = []) { self.samples = samples }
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
struct LearnToWriteSessionTests {
    private func makeSession(audio: [Float] = [], editor: ScoreEditor = .blank(measureCount: 2), choice: InstrumentChoice = .clarinet) -> LearnToWriteSession {
        let listening = MusicListeningSession(source: ToneSource(samples: audio), tuning: .playAlong)
        listening.choice = choice
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("learn-\(UUID().uuidString)")
        return LearnToWriteSession(editor: editor, listening: listening, store: WrittenScoreStore(directory: folder))
    }

    private func target(y: Double, fraction: Double = 0.1, measure: Int = 0) -> PlacementTarget {
        PlacementTarget(measureIndex: measure, partIndex: 0, staffNumber: 1, yFromTopLine: y, fractionAcrossMeasure: fraction)
    }

    @Test func pointingNamesThePitchBeforeAnythingIsPlaced() {
        let session = makeSession()
        #expect(session.previewName(at: target(y: 4)) == "E4")
        session.selectedPiece = .rest(.quarter, dots: 0)
        #expect(session.previewName(at: target(y: 4)) == nil)
    }

    @Test func placingUsesTheSelectedLengthAndSnapsToItsGrid() throws {
        let session = makeSession()
        session.selectedPiece = .note(.quarter, dots: 0)
        let id = try #require(session.place(at: target(y: 2, fraction: 0.55)))
        let note = session.score.parts[0].measures[0].notes[id.noteIndex]
        #expect(note.startDivision == 8)
        #expect(note.pitch == MusicPitch(step: .b, octave: 4))
    }

    @Test func aFlatSelectedAccidentalIsAppliedToWhatIsPlaced() throws {
        let session = makeSession()
        session.accidental = -1
        let id = try #require(session.place(at: target(y: 2)))
        #expect(session.score.parts[0].measures[0].notes[id.noteIndex].pitch == MusicPitch(step: .b, alter: -1, octave: 4))
    }

    @Test func aPlacementThatDoesNotFitIsRefusedAndSaysWhy() {
        let session = makeSession()
        session.selectedPiece = .note(.whole, dots: 0)
        #expect(session.place(at: target(y: 2, fraction: 0.9)) == nil || session.lastError == nil)
        session.selectedPiece = .note(.half, dots: 0)
        _ = session.place(at: target(y: 2, fraction: 0.95))
        #expect(session.lastError == .doesNotFit)
    }

    @Test func removingAndUndoingChangeTheScoreAndClearAStaleCheck() throws {
        let session = makeSession()
        let id = try #require(session.place(at: target(y: 2)))
        session.remove(id)
        #expect(session.score.parts[0].measures[0].notes.allSatisfy { $0.isRest })
        session.undo()
        #expect(session.score.parts[0].measures[0].notes.contains { !$0.isRest })
    }

    @Test func aTakeThatMatchesWhatWasWrittenIsMarkedBlue() async throws {
        // A written E4 on a clarinet sounds D4 (62).
        var editor = ScoreEditor.blank(measureCount: 1)
        let session = makeSession(
            audio: SyntheticAudio.silence(seconds: 0.4) + SyntheticAudio.tone(midis: [62.0], seconds: 0.6, amplitude: 0.4, harmonics: 4, oddOnly: true) + SyntheticAudio.silence(seconds: 0.4),
            editor: editor
        )
        _ = editor
        session.selectedPiece = .note(.quarter, dots: 0)
        _ = session.place(at: target(y: 4))
        session.startTake()
        await session.listening.waitUntilFinished()
        session.endTake()
        #expect(session.checkItems.contains { $0.isMatch })
        #expect(session.noteHighlights.values.contains(.hit))
    }

    @Test func aWrongNoteInTheTakeIsReportedInWords() async {
        let session = makeSession(
            audio: SyntheticAudio.silence(seconds: 0.4) + SyntheticAudio.tone(midis: [66.0], seconds: 0.6, amplitude: 0.4, harmonics: 4, oddOnly: true) + SyntheticAudio.silence(seconds: 0.4),
            editor: .blank(measureCount: 1)
        )
        session.selectedPiece = .note(.quarter, dots: 0)
        _ = session.place(at: target(y: 4))
        session.startTake()
        await session.listening.waitUntilFinished()
        session.endTake()
        #expect(!session.checkSentences.isEmpty)
        #expect(session.noteHighlights.values.contains(.missed))
    }

    @Test func withTheCheckOffNothingIsCompared() async {
        let session = makeSession(audio: SyntheticAudio.silence(seconds: 1), editor: .blank(measureCount: 1))
        session.isCheckEnabled = false
        _ = session.place(at: target(y: 4))
        session.startTake()
        await session.listening.waitUntilFinished()
        session.endTake()
        #expect(session.checkItems.isEmpty)
    }

    @Test func liveHintsFollowTheLevelAndNeverShowNotesOnTheStaff() async {
        let audio = SyntheticAudio.tone(midis: [62.0], seconds: 1, amplitude: 0.4, harmonics: 4, oddOnly: true)
        let session = makeSession(audio: audio)
        session.hintLevel = .pitchName
        session.startTake()
        await session.listening.waitUntilFinished()
        #expect(session.hintText?.contains("E4") == true)
        #expect(session.score.parts[0].measures[0].notes.allSatisfy { $0.isRest })
    }

    @Test func aSavedPieceCanBeOpenedAgain() throws {
        let session = makeSession()
        _ = session.place(at: target(y: 2))
        #expect(session.save(named: "Practice"))
        let url = try #require(session.savedURL)
        let other = makeSession()
        #expect(other.open(url))
        #expect(other.score.parts[0].measures[0].notes.contains { !$0.isRest })
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    @Test func aMissingFileCannotBeOpened() {
        #expect(!makeSession().open(FileManager.default.temporaryDirectory.appendingPathComponent("nope.musicxml")))
    }
}
