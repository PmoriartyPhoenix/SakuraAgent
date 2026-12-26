import Testing
import Foundation
@testable import SakuraAgent

struct MusicXMLParserTests {
    private func parse(_ xml: String) throws -> MusicScore {
        try MusicXMLParser.parse(data: Data(xml.utf8))
    }

    /// A small piano score: two staves, a trill-like E5/D#5 figure in the right
    /// hand over a left-hand A2 and a chord, in 3/8 with a tempo and two sharps off.
    private let pianoScoreXML = """
    <?xml version="1.0" encoding="UTF-8"?>
    <score-partwise version="3.1">
      <work><work-title>Für Elise</work-title></work>
      <identification><creator type="composer">Ludwig van Beethoven</creator></identification>
      <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
      <part id="P1">
        <measure number="1">
          <attributes>
            <divisions>4</divisions>
            <key><fifths>0</fifths></key>
            <time><beats>3</beats><beat-type>8</beat-type></time>
            <staves>2</staves>
            <clef number="1"><sign>G</sign><line>2</line></clef>
            <clef number="2"><sign>F</sign><line>4</line></clef>
          </attributes>
          <direction><sound tempo="72"/></direction>
          <note><pitch><step>E</step><octave>5</octave></pitch><duration>2</duration><voice>1</voice><type>16th</type><staff>1</staff></note>
          <note><pitch><step>D</step><alter>1</alter><octave>5</octave></pitch><duration>2</duration><voice>1</voice><type>16th</type><staff>1</staff></note>
          <note><pitch><step>E</step><octave>5</octave></pitch><duration>2</duration><voice>1</voice><type>16th</type><staff>1</staff></note>
          <backup><duration>6</duration></backup>
          <note><rest/><duration>2</duration><voice>2</voice><staff>2</staff></note>
          <note><pitch><step>A</step><octave>2</octave></pitch><duration>2</duration><voice>2</voice><type>16th</type><staff>2</staff></note>
          <note><chord/><pitch><step>E</step><octave>3</octave></pitch><duration>2</duration><voice>2</voice><type>16th</type><staff>2</staff></note>
        </measure>
        <measure number="2">
          <note><pitch><step>C</step><octave>5</octave></pitch><duration>2</duration><voice>1</voice><type>16th</type><staff>1</staff></note>
        </measure>
      </part>
    </score-partwise>
    """

    @Test func readsTitleComposerPartNameAndTempo() throws {
        let score = try parse(pianoScoreXML)
        #expect(score.title == "Für Elise")
        #expect(score.composer == "Ludwig van Beethoven")
        #expect(score.parts.count == 1)
        #expect(score.parts[0].name == "Piano")
        #expect(score.parts[0].staffCount == 2)
        #expect(score.initialTempoBeatsPerMinute == 72)
        #expect(score.measureCount == 2)
    }

    @Test func readsPitchesWithAccidentals() throws {
        let notes = try parse(pianoScoreXML).parts[0].measures[0].notes
        #expect(notes[0].pitch == MusicPitch(step: .e, octave: 5))
        #expect(notes[1].pitch == MusicPitch(step: .d, alter: 1, octave: 5))
        #expect(notes[1].pitch?.midiNumber == 75)
        #expect(notes[0].noteType == .sixteenth)
    }

    @Test func rightHandNotesAdvanceInTime() throws {
        let rightHand = try parse(pianoScoreXML).parts[0].measures[0].notes.filter { $0.staffNumber == 1 }
        #expect(rightHand.map(\.startDivision) == [0, 2, 4])
    }

    @Test func backupRestartsTheLeftHandAtTheMeasureStart() throws {
        let leftHand = try parse(pianoScoreXML).parts[0].measures[0].notes.filter { $0.staffNumber == 2 }
        #expect(leftHand.first?.isRest == true)
        #expect(leftHand.first?.startDivision == 0)
        #expect(leftHand[1].startDivision == 2)
    }

    @Test func chordMembersShareTheSameStart() throws {
        let leftHand = try parse(pianoScoreXML).parts[0].measures[0].notes.filter { $0.staffNumber == 2 && !$0.isRest }
        #expect(leftHand.count == 2)
        #expect(leftHand[0].startDivision == leftHand[1].startDivision)
        #expect(leftHand[1].isChordMember)
        #expect(!leftHand[0].isChordMember)
    }

    @Test func readsClefsPerStaffAndTimeSignature() throws {
        let measure = try parse(pianoScoreXML).parts[0].measures[0]
        #expect(measure.clefsByStaff[1] == .treble)
        #expect(measure.clefsByStaff[2] == .bass)
        #expect(measure.beatsPerMeasure == 3)
        #expect(measure.beatUnit == 8)
        #expect(measure.divisionsPerQuarter == 4)
        #expect(measure.fullMeasureDivisions == 6)
    }

    @Test func attributesCarryForwardIntoLaterMeasures() throws {
        let second = try parse(pianoScoreXML).parts[0].measures[1]
        #expect(second.divisionsPerQuarter == 4)
        #expect(second.beatsPerMeasure == 3)
        #expect(second.clefsByStaff[2] == .bass)
    }

    @Test func readsKeySignatureFlatsAndSharps() throws {
        let xml = """
        <score-partwise><part-list><score-part id="P1"><part-name>Clarinet</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions><key><fifths>-2</fifths></key></attributes>
        <note><pitch><step>B</step><alter>-1</alter><octave>4</octave></pitch><duration>4</duration></note></measure></part></score-partwise>
        """
        let measure = try parse(xml).parts[0].measures[0]
        #expect(measure.keyFifths == -2)
        #expect(measure.notes[0].pitch?.midiNumber == 70)
    }

    @Test func tiesAreFlagged() throws {
        let xml = """
        <score-partwise><part-list><score-part id="P1"><part-name>P</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions></attributes>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>2</duration><tie type="start"/></note>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>2</duration><tie type="stop"/></note>
        </measure></part></score-partwise>
        """
        let notes = try parse(xml).parts[0].measures[0].notes
        #expect(notes[0].tiesToNext)
        #expect(!notes[0].tiedFromPrevious)
        #expect(notes[1].tiedFromPrevious)
    }

    @Test func graceNotesTakeNoTime() throws {
        let xml = """
        <score-partwise><part-list><score-part id="P1"><part-name>P</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>2</divisions></attributes>
        <note><grace/><pitch><step>D</step><octave>5</octave></pitch></note>
        <note><pitch><step>C</step><octave>5</octave></pitch><duration>2</duration></note>
        </measure></part></score-partwise>
        """
        let notes = try parse(xml).parts[0].measures[0].notes
        #expect(notes[0].isGraceNote)
        #expect(notes[0].durationDivisions == 0)
        #expect(notes[1].startDivision == 0)
    }

    @Test func dotsAreCounted() throws {
        let xml = """
        <score-partwise><part-list><score-part id="P1"><part-name>P</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>2</divisions></attributes>
        <note><pitch><step>C</step><octave>5</octave></pitch><duration>3</duration><type>quarter</type><dot/></note>
        </measure></part></score-partwise>
        """
        #expect(try parse(xml).parts[0].measures[0].notes[0].dotCount == 1)
    }

    @Test func additiveTimeSignaturesAreSummed() throws {
        let xml = """
        <score-partwise><part-list><score-part id="P1"><part-name>P</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions>
        <time><beats>3+2</beats><beat-type>8</beat-type></time></attributes></measure></part></score-partwise>
        """
        #expect(try parse(xml).parts[0].measures[0].beatsPerMeasure == 5)
    }

    @Test func repeatsAndEndingsFeedPlaybackOrder() throws {
        let xml = """
        <score-partwise><part-list><score-part id="P1"><part-name>P</part-name></score-part></part-list>
        <part id="P1">
        <measure number="1"><attributes><divisions>1</divisions></attributes>
          <barline location="left"><repeat direction="forward"/></barline>
          <note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration></note></measure>
        <measure number="2">
          <barline location="left"><ending number="1" type="start"/></barline>
          <note><pitch><step>D</step><octave>4</octave></pitch><duration>4</duration></note>
          <barline location="right"><ending number="1" type="stop"/><repeat direction="backward"/></barline></measure>
        <measure number="3">
          <barline location="left"><ending number="2" type="start"/></barline>
          <note><pitch><step>E</step><octave>4</octave></pitch><duration>4</duration></note>
          <barline location="right"><ending number="2" type="stop"/></barline></measure>
        <measure number="4"><note><pitch><step>F</step><octave>4</octave></pitch><duration>4</duration></note></measure>
        </part></score-partwise>
        """
        let measures = try parse(xml).parts[0].measures
        #expect(measures[0].startsRepeat)
        #expect(measures[1].endsRepeat)
        #expect(measures[1].endingNumbers == [1])
        #expect(measures[2].endingNumbers == [2])
        #expect(measures[3].endingNumbers.isEmpty)
        #expect(PlaybackOrder.measureIndices(for: measures) == [0, 1, 0, 2, 3])
    }

    @Test func backwardRepeatTimesAttributeIsRead() throws {
        let xml = """
        <score-partwise><part-list><score-part id="P1"><part-name>P</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions></attributes>
        <barline location="right"><repeat direction="backward" times="3"/></barline></measure></part></score-partwise>
        """
        #expect(try parse(xml).parts[0].measures[0].repeatPlayCount == 3)
    }

    @Test func movementTitleIsUsedWhenThereIsNoWorkTitle() throws {
        let xml = """
        <score-partwise><movement-title>Ode to Joy</movement-title>
        <part-list><score-part id="P1"><part-name>P</part-name></score-part></part-list>
        <part id="P1"><measure number="1"/></part></score-partwise>
        """
        #expect(try parse(xml).title == "Ode to Joy")
    }

    @Test func malformedXMLThrows() {
        #expect(throws: MusicXMLParserError.self) {
            try parse("<score-partwise><part")
        }
    }

    @Test func documentWithoutPartsThrows() {
        #expect(throws: MusicXMLParserError.noParts) {
            try parse("<score-partwise><part-list/></score-partwise>")
        }
    }
}
