import Testing
import Foundation
@testable import SakuraAgent

struct PlaybackOrderTests {
    private func measure(
        _ number: Int,
        startsRepeat: Bool = false,
        endsRepeat: Bool = false,
        playCount: Int = 2,
        endings: [Int] = []
    ) -> MusicMeasure {
        MusicMeasure(
            number: String(number), notes: [], divisionsPerQuarter: 1,
            beatsPerMeasure: 4, beatUnit: 4, keyFifths: 0, clefsByStaff: [1: .treble],
            startsRepeat: startsRepeat, endsRepeat: endsRepeat, repeatPlayCount: playCount,
            endingNumbers: endings, tempoBeatsPerMinute: nil
        )
    }

    @Test func noRepeatsPlaysEveryMeasureOnce() {
        let measures = (1...4).map { measure($0) }
        #expect(PlaybackOrder.measureIndices(for: measures) == [0, 1, 2, 3])
    }

    @Test func simpleRepeatPlaysTheSectionTwice() {
        let measures = [measure(1, startsRepeat: true), measure(2, endsRepeat: true), measure(3)]
        #expect(PlaybackOrder.measureIndices(for: measures) == [0, 1, 0, 1, 2])
    }

    @Test func repeatWithoutForwardSignReturnsToTheStart() {
        let measures = [measure(1), measure(2, endsRepeat: true), measure(3)]
        #expect(PlaybackOrder.measureIndices(for: measures) == [0, 1, 0, 1, 2])
    }

    @Test func firstAndSecondEndingsPlayOnTheirOwnPass() {
        let measures = [
            measure(1, startsRepeat: true),
            measure(2, endsRepeat: true, endings: [1]),
            measure(3, endings: [2]),
            measure(4)
        ]
        #expect(PlaybackOrder.measureIndices(for: measures) == [0, 1, 0, 2, 3])
    }

    @Test func repeatPlayCountOfThreePlaysThreeTimes() {
        let measures = [measure(1, startsRepeat: true), measure(2, endsRepeat: true, playCount: 3)]
        #expect(PlaybackOrder.measureIndices(for: measures) == [0, 1, 0, 1, 0, 1])
    }

    @Test func emptyScoreHasNoOrder() {
        #expect(PlaybackOrder.measureIndices(for: []).isEmpty)
    }

    @Test func malformedRepeatDataStillTerminates() {
        let measures = [measure(1, startsRepeat: true, endsRepeat: true, playCount: Int.max)]
        let order = PlaybackOrder.measureIndices(for: measures)
        #expect(order.count <= 50)
    }
}
