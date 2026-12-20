import Testing
import Foundation
@testable import SakuraAgent

struct TupletAndSlurParsingTests {
    private func score(_ measureBody: String) throws -> MusicScore {
        let xml = """
        <?xml version="1.0"?>
        <score-partwise>
        <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>6</divisions></attributes>\(measureBody)</measure></part>
        </score-partwise>
        """
        return try MusicXMLParser.parse(data: Data(xml.utf8))
    }

    private func tripletNote(_ step: String) -> String {
        """
        <note><pitch><step>\(step)</step><octave>4</octave></pitch><duration>2</duration><type>eighth</type>
        <time-modification><actual-notes>3</actual-notes><normal-notes>2</normal-notes></time-modification></note>
        """
    }

    @Test func tripletNotesCarryTheirRatio() throws {
        let measure = try #require(score(tripletNote("C") + tripletNote("D") + tripletNote("E")).parts.first?.measures.first)
        #expect(measure.notes.count == 3)
        #expect(measure.notes.allSatisfy { $0.tuplet == MusicTupletRatio(actualNotes: 3, normalNotes: 2) })
        #expect(measure.notes.map(\.startDivision) == [0, 2, 4])
    }

    @Test func plainNotesHaveNoTupletAndNoSlur() throws {
        let note = try #require(score("<note><pitch><step>C</step><octave>4</octave></pitch><duration>6</duration><type>quarter</type></note>")
            .parts.first?.measures.first?.notes.first)
        #expect(note.tuplet == nil)
        #expect(note.slurStartCount == 0)
        #expect(note.slurStopCount == 0)
    }

    @Test func slurStartAndStopAreRecordedOnTheirNotes() throws {
        let body = """
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>6</duration><type>quarter</type>
        <notations><slur type="start" number="1"/></notations></note>
        <note><pitch><step>E</step><octave>4</octave></pitch><duration>6</duration><type>quarter</type>
        <notations><slur type="stop" number="1"/></notations></note>
        """
        let notes = try #require(score(body).parts.first?.measures.first?.notes)
        #expect(notes[0].slurStartCount == 1 && notes[0].slurStopCount == 0)
        #expect(notes[1].slurStopCount == 1 && notes[1].slurStartCount == 0)
    }

    @Test func slurStateDoesNotLeakIntoTheNextNote() throws {
        let body = """
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>6</duration><type>quarter</type>
        <notations><slur type="start"/></notations></note>
        <note><pitch><step>D</step><octave>4</octave></pitch><duration>6</duration><type>quarter</type></note>
        """
        let notes = try #require(score(body).parts.first?.measures.first?.notes)
        #expect(notes[1].slurStartCount == 0)
        #expect(notes[1].tuplet == nil)
    }

    @Test func overlappingSlursOnOneNoteAreBothCounted() throws {
        let body = """
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>6</duration><type>quarter</type>
        <notations><slur type="start" number="1"/><slur type="start" number="2"/></notations></note>
        """
        let note = try #require(score(body).parts.first?.measures.first?.notes.first)
        #expect(note.slurStartCount == 2)
    }

    @Test func incompleteTimeModificationIsIgnored() throws {
        let body = """
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>6</duration><type>quarter</type>
        <time-modification><actual-notes>3</actual-notes></time-modification></note>
        """
        #expect(try #require(score(body).parts.first?.measures.first?.notes.first).tuplet == nil)
    }
}
