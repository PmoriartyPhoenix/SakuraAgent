import Testing
import Foundation
@testable import SakuraAgent

struct BundledSampleScoresTests {
    private let furElise = BundledSampleScores.all[0]

    @Test func everyListedSampleIsInTheAppBundle() {
        for sample in BundledSampleScores.all {
            #expect(BundledSampleScores.url(for: sample) != nil, "missing \(sample.resourceName)")
        }
    }

    @Test func missingSampleThrows() async {
        let missing = BundledSampleScore(title: "x", composer: "y", resourceName: "no-such-score", fileExtension: "mid")
        await #expect(throws: ScoreImportError.unreadableFile) {
            _ = try await BundledSampleScores.load(missing)
        }
    }

    @Test func furEliseImportsAsATwoStaffPianoPiece() async throws {
        let score = try await BundledSampleScores.load(furElise)
        #expect(score.title == "Für Elise")
        #expect(score.composer == "Ludwig van Beethoven")
        let part = try #require(score.parts.first)
        #expect(part.staffCount == 2)
        // The piece is 3/8; every measure must be filled exactly (rests included) for voice 1 of each staff.
        let firstMeasure = try #require(part.measures.first)
        #expect(firstMeasure.beatsPerMeasure == 3)
        #expect(firstMeasure.beatUnit == 8)
        #expect(score.measureCount > 40)
    }

    @Test func furEliseOpensWithTheFamousEMinorThirdMotif() async throws {
        let score = try await BundledSampleScores.load(furElise)
        let part = try #require(score.parts.first)
        // E5 D#5 | E5 D#5 E5 B4 D5 C5 | A4: the right-hand opening (an eighth-note pickup, then 3/8 measures).
        // Sort inside each measure (start times restart at every barline).
        let openingPitches = part.measures.prefix(3).flatMap { measure in
            measure.notes
                .filter { !$0.isRest && $0.staffNumber == 1 }
                .sorted { $0.startDivision < $1.startDivision }
                .compactMap { $0.pitch?.midiNumber }
        }
        #expect(openingPitches.starts(with: [76, 75, 76, 75, 76, 71, 74, 72, 69]))
    }

    @Test func furElisePlaybackOrderPlaysEveryMeasureAtLeastOnce() async throws {
        let score = try await BundledSampleScores.load(furElise)
        let measures = try #require(score.parts.first?.measures)
        let order = PlaybackOrder.measureIndices(for: measures)
        #expect(Set(order).count == measures.count)
    }

    // MARK: Ode to Joy (MusicXML, piano and clarinet)

    @Test func odeToJoyPianoHasTwoStavesAndItsMarks() async throws {
        let score = try await BundledSampleScores.load(BundledSampleScores.all[1])
        let part = try #require(score.parts.first)
        #expect(part.staffCount == 2)
        #expect(part.measures.count == 8)
        #expect(part.measures[0].directions.contains { $0.kind == .dynamic("mf") })
        #expect(part.measures[0].notes.first?.fingering == "3")
        #expect(part.measures[7].notes.contains { $0.ornaments.contains(.fermata) })
        #expect(part.measures[7].endBarStyle == .final)
        // Every measure is filled in both hands.
        for measure in part.measures {
            for staff in 1...2 {
                let total = measure.notes.filter { $0.staffNumber == staff }.reduce(0) { $0 + $1.durationDivisions }
                #expect(total == measure.fullMeasureDivisions)
            }
        }
    }

    @Test func odeToJoyClarinetIsWrittenInDMajorAndSoundsInC() async throws {
        let score = try await BundledSampleScores.load(BundledSampleScores.all[2])
        let part = try #require(score.parts.first)
        #expect(part.transposeSemitones == -2)
        #expect(part.measures[0].keyFifths == 2)
        #expect(part.measures[3].notes.contains { $0.articulations.contains(.breathMark) })
        // Written F♯4 sounds as E4 (MIDI 64), the piece's first note in C.
        let events = ScorePlaybackBuilder.build(score: score).events
        #expect(events.first?.midiNumber == 64)
        #expect(events.count == 30)
    }

    @Test func bothOdeToJoyVersionsSoundTheSameNotes() async throws {
        let piano = try await BundledSampleScores.load(BundledSampleScores.all[1])
        let clarinet = try await BundledSampleScores.load(BundledSampleScores.all[2])
        let pianoMelody = ScorePlaybackBuilder.build(score: piano).events.filter { $0.staffNumber == 1 }.map(\.midiNumber)
        let clarinetMelody = ScorePlaybackBuilder.build(score: clarinet).events.map(\.midiNumber)
        #expect(pianoMelody == clarinetMelody)
    }
}
