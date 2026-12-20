import Testing
import Foundation
@testable import SakuraAgent

/// D.C. / D.S. / coda / fine behavior of `PlaybackOrder`, plus reading those
/// marks from MusicXML `<sound>` elements.
struct PlaybackOrderNavigationTests {
    private func measure(
        _ number: Int,
        startsRepeat: Bool = false,
        endsRepeat: Bool = false,
        endings: [Int] = [],
        navigation: MusicNavigationMarks = MusicNavigationMarks()
    ) -> MusicMeasure {
        MusicMeasure(
            number: String(number), notes: [], divisionsPerQuarter: 1,
            beatsPerMeasure: 4, beatUnit: 4, keyFifths: 0, clefsByStaff: [1: .treble],
            startsRepeat: startsRepeat, endsRepeat: endsRepeat, repeatPlayCount: 2,
            endingNumbers: endings, tempoBeatsPerMinute: nil, navigation: navigation
        )
    }

    @Test func daCapoReturnsToTheStartAndPlaysThroughAgain() {
        let measures = [measure(1), measure(2), measure(3, navigation: .init(isDaCapo: true))]
        #expect(PlaybackOrder.measureIndices(for: measures) == [0, 1, 2, 0, 1, 2])
    }

    @Test func daCapoAlFineStopsAtFine() {
        let measures = [
            measure(1),
            measure(2, navigation: .init(isFine: true)),
            measure(3, navigation: .init(isDaCapo: true)),
        ]
        // Fine is ignored on the first pass and ends the piece on the second.
        #expect(PlaybackOrder.measureIndices(for: measures) == [0, 1, 2, 0, 1])
    }

    @Test func dalSegnoJumpsBackToTheSegnoMeasure() {
        let measures = [
            measure(1),
            measure(2, navigation: .init(segnoLabel: "A")),
            measure(3),
            measure(4, navigation: .init(dalSegnoLabel: "A")),
        ]
        #expect(PlaybackOrder.measureIndices(for: measures) == [0, 1, 2, 3, 1, 2, 3])
    }

    @Test func dalSegnoAlCodaLeapsToTheCodaAfterTheJump() {
        let measures = [
            measure(1),
            measure(2, navigation: .init(segnoLabel: "A")),
            measure(3, navigation: .init(toCodaLabel: "C")),
            measure(4, navigation: .init(dalSegnoLabel: "A")),
            measure(5, navigation: .init(codaLabel: "C")),
        ]
        // To Coda is ignored on the first pass; after the D.S. it jumps to the coda.
        #expect(PlaybackOrder.measureIndices(for: measures) == [0, 1, 2, 3, 1, 2, 4])
    }

    @Test func repeatsAreNotTakenAgainAfterDaCapo() {
        let measures = [
            measure(1, startsRepeat: true),
            measure(2, endsRepeat: true),
            measure(3, navigation: .init(isDaCapo: true)),
        ]
        // First pass repeats (0,1,0,1,2); after D.C. the repeat is skipped (0,1,2).
        #expect(PlaybackOrder.measureIndices(for: measures) == [0, 1, 0, 1, 2, 0, 1, 2])
    }

    @Test func onlyTheLastEndingIsPlayedAfterDaCapo() {
        let measures = [
            measure(1, startsRepeat: true),
            measure(2, endsRepeat: true, endings: [1]),
            measure(3, endings: [2], navigation: .init(isDaCapo: true)),
        ]
        // Pass 1: 0,1 then repeat; pass 2: 0,2 then D.C.; after: 0, (skip first ending) 2.
        #expect(PlaybackOrder.measureIndices(for: measures) == [0, 1, 0, 2, 0, 2])
    }

    @Test func missingSegnoLabelDoesNotLoop() {
        let measures = [measure(1), measure(2, navigation: .init(dalSegnoLabel: "Nowhere"))]
        #expect(PlaybackOrder.measureIndices(for: measures) == [0, 1])
    }

    @Test func parserReadsNavigationAttributesFromSoundElements() throws {
        let xml = """
        <?xml version="1.0"?>
        <score-partwise>
          <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
          <part id="P1">
            <measure number="1">
              <attributes><divisions>1</divisions></attributes>
              <direction><sound segno="A"/></direction>
            </measure>
            <measure number="2">
              <direction><sound tocoda="C"/></direction>
              <direction><sound dalsegno="A"/></direction>
            </measure>
            <measure number="3">
              <direction><sound coda="C"/></direction>
              <direction><sound dacapo="yes" fine="yes"/></direction>
            </measure>
          </part>
        </score-partwise>
        """
        let score = try MusicXMLParser.parse(data: Data(xml.utf8))
        let measures = try #require(score.parts.first?.measures)
        #expect(measures[0].navigation.segnoLabel == "A")
        #expect(measures[1].navigation.toCodaLabel == "C")
        #expect(measures[1].navigation.dalSegnoLabel == "A")
        #expect(measures[2].navigation.codaLabel == "C")
        #expect(measures[2].navigation.isDaCapo)
        #expect(measures[2].navigation.isFine)
        #expect(measures[0].navigation.isEmpty == false)
        #expect(MusicNavigationMarks().isEmpty)
    }
}
