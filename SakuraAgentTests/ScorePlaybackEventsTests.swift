import Testing
import Foundation
@testable import SakuraAgent

struct ScorePlaybackEventsTests {
    /// A one-part piece, 6 divisions per quarter, 4/4. `partExtra` goes inside `<part>` before the measures.
    private func timeline(_ measures: String, attributes: String = "", tempo: String = "") throws -> PlaybackTimeline {
        let xml = """
        <?xml version="1.0"?>
        <score-partwise>
        <part-list><score-part id="P1"><part-name>Part</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>6</divisions>\(attributes)</attributes>\(tempo)\(measures)
        </measure></part>
        </score-partwise>
        """
        return ScorePlaybackBuilder.build(score: try MusicXMLParser.parse(data: Data(xml.utf8)))
    }

    private func note(_ step: String = "C", _ octave: Int = 4, _ duration: Int = 6, extra: String = "", prefix: String = "") -> String {
        "<note>\(prefix)<pitch><step>\(step)</step><octave>\(octave)</octave></pitch><duration>\(duration)</duration><type>quarter</type>\(extra)</note>"
    }

    private func dynamic(_ name: String) -> String {
        "<direction><direction-type><dynamics><\(name)/></dynamics></direction-type></direction>"
    }

    // MARK: Basics

    @Test func plainNotesGetTimesAndPitches() throws {
        let events = try timeline(note("C") + note("E")).events
        #expect(events.map(\.midiNumber) == [60, 64])
        #expect(events.map(\.startQuarter) == [0, 1])
        #expect(events.map(\.durationQuarters) == [1, 1])
    }

    @Test func tiedNotesSoundAsOne() throws {
        let tied = note("C", extra: "<tie type=\"start\"/>") + note("C", extra: "<tie type=\"stop\"/>")
        let events = try timeline(tied).events
        #expect(events.count == 1)
        #expect(events[0].durationQuarters == 2)
    }

    @Test func cueNotesAreSilent() throws {
        let events = try timeline(note("C", prefix: "<cue/>") + note("E")).events
        #expect(events.map(\.midiNumber) == [64])
    }

    // MARK: Transposition (B♭ clarinet)

    @Test func aBFlatClarinetPartSoundsAWholeToneBelowWritten() throws {
        let events = try timeline(note("C", 5), attributes: "<transpose><diatonic>-1</diatonic><chromatic>-2</chromatic></transpose>").events
        #expect(events.first?.midiNumber == 72 - 2)
    }

    @Test func transposeReadsOctaveChange() throws {
        let xml = """
        <?xml version="1.0"?>
        <score-partwise><part-list><score-part id="P1"><part-name>x</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions><transpose><chromatic>0</chromatic><octave-change>-1</octave-change></transpose></attributes></measure></part>
        </score-partwise>
        """
        #expect(try MusicXMLParser.parse(data: Data(xml.utf8)).parts.first?.transposeSemitones == -12)
    }

    // MARK: Dynamics

    @Test func dynamicsSetLoudness() throws {
        let events = try timeline(dynamic("p") + note("C") + dynamic("f") + note("D")).events
        #expect(events[0].velocity == 64)
        #expect(events[1].velocity == 112)
    }

    @Test func crescendoRampsTowardTheNextDynamic() throws {
        let body = dynamic("p") + "<direction><direction-type><wedge type=\"crescendo\"/></direction-type></direction>"
            + note("C") + note("D") + note("E") + note("F")
            + "<direction><direction-type><wedge type=\"stop\"/></direction-type></direction>" + dynamic("f") + note("G")
        let events = try timeline(body).events
        let velocities = events.map(\.velocity)
        #expect(velocities[0] == 64)
        #expect(velocities[1] > velocities[0] && velocities[2] > velocities[1] && velocities[3] > velocities[2])
        #expect(velocities[4] == 112)
    }

    @Test func accentsAndSforzandoStrikeHarder() throws {
        let events = try timeline(dynamic("mp") + note("C") + note("D", extra: "<notations><articulations><accent/></articulations></notations>")
            + dynamic("sfz") + note("E")).events
        #expect(events[1].velocity > events[0].velocity)
        #expect(events[2].velocity > events[0].velocity)
    }

    // MARK: Articulation and ornaments

    @Test func staccatoShortensTheSound() throws {
        let events = try timeline(note("C", extra: "<notations><articulations><staccato/></articulations></notations>")).events
        #expect(events[0].durationQuarters == 0.5)
    }

    @Test func trillAlternatesAndEndsOnTheMainNote() throws {
        let events = try timeline(note("C", 5, 12, extra: "<notations><ornaments><trill-mark/></ornaments></notations>")).events
        #expect(events.count >= 3)
        #expect(events.count % 2 == 1)
        #expect(events.first?.midiNumber == 72)
        #expect(events.last?.midiNumber == 72)
        // C5 in C major: the note above is D5, two semitones up.
        #expect(events[1].midiNumber == 74)
        // The pieces together fill the written length.
        #expect(abs((events.last?.endQuarter ?? 0) - 2) < 1e-9)
    }

    @Test func trillUsesTheKeySignatureForTheUpperNote() throws {
        // In G major (one sharp) the note above E5 is F♯5: one semitone, not two.
        let events = try timeline(note("E", 5, 12, extra: "<notations><ornaments><trill-mark/></ornaments></notations>"), attributes: "<key><fifths>1</fifths></key>").events
        #expect(events[1].midiNumber == 76 + 2)
        // And the note above B4 in G major is C5: one semitone.
        let second = try timeline(note("B", 4, 12, extra: "<notations><ornaments><trill-mark/></ornaments></notations>"), attributes: "<key><fifths>1</fifths></key>").events
        #expect(second[1].midiNumber == 71 + 1)
    }

    @Test func mordentGoesBelowAndInvertedMordentAbove() throws {
        let mordent = try timeline(note("E", 4, 6, extra: "<notations><ornaments><mordent/></ornaments></notations>")).events
        #expect(mordent.map(\.midiNumber) == [64, 62, 64])
        let inverted = try timeline(note("E", 4, 6, extra: "<notations><ornaments><inverted-mordent/></ornaments></notations>")).events
        #expect(inverted.map(\.midiNumber) == [64, 65, 64])
    }

    @Test func turnPlaysUpperMainLowerMain() throws {
        let events = try timeline(note("E", 4, 12, extra: "<notations><ornaments><turn/></ornaments></notations>")).events
        #expect(events.map(\.midiNumber) == [65, 64, 62, 64])
    }

    // MARK: Grace notes, arpeggio, fermata

    @Test func graceNoteTakesTimeFromTheMainNote() throws {
        let body = "<note><grace slash=\"yes\"/><pitch><step>D</step><octave>4</octave></pitch><type>eighth</type></note>" + note("C")
        let events = try timeline(body).events
        #expect(events.map(\.midiNumber) == [62, 60])
        #expect(events[0].startQuarter == 0)
        #expect(events[1].startQuarter == events[0].endQuarter)
        // The main note still ends where it was written to end.
        #expect(abs(events[1].endQuarter - 1) < 1e-9)
    }

    @Test func arpeggioRollsUpward() throws {
        let body = note("C", extra: "<notations><arpeggiate/></notations>")
            + note("E", extra: "<notations><arpeggiate/></notations>", prefix: "<chord/>")
            + note("G", extra: "<notations><arpeggiate/></notations>", prefix: "<chord/>")
        let events = try timeline(body).events
        #expect(events.map(\.midiNumber) == [60, 64, 67])
        #expect(events[0].startQuarter < events[1].startQuarter)
        #expect(events[1].startQuarter < events[2].startQuarter)
        // Every note still ends together.
        #expect(Set(events.map { ($0.endQuarter * 1000).rounded() }).count == 1)
    }

    @Test func fermataHoldsTheTimeline() throws {
        let timeline = try timeline(note("C", extra: "<notations><fermata/></notations>") + note("D"))
        // 100 beats per minute by default: a quarter is 0.6 s, so the second note starts after 1.2 s instead of 0.6 s.
        #expect(abs(timeline.seconds(atQuarter: 1) - 1.2) < 1e-6)
        #expect(abs(timeline.seconds(atQuarter: 0) - 0) < 1e-6)
    }

    // MARK: Tempo, repeats, measure repeat

    @Test func tempoMarkChangesSeconds() throws {
        let timeline = try timeline(note("C") + note("D"), tempo: "<direction><direction-type><words>x</words></direction-type><sound tempo=\"60\"/></direction>")
        #expect(abs(timeline.seconds(atQuarter: 2) - 2) < 1e-6)
    }

    @Test func repeatedSectionIsPlayedTwice() throws {
        let xml = """
        <?xml version="1.0"?>
        <score-partwise><part-list><score-part id="P1"><part-name>x</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions></attributes>
        <barline location="left"><repeat direction="forward"/></barline>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>whole</type></note>
        <barline location="right"><repeat direction="backward"/></barline></measure></part>
        </score-partwise>
        """
        let events = ScorePlaybackBuilder.build(score: try MusicXMLParser.parse(data: Data(xml.utf8))).events
        #expect(events.map(\.startQuarter) == [0, 4])
    }

    @Test func measureRepeatSignPlaysThePreviousMeasureAgain() throws {
        let xml = """
        <?xml version="1.0"?>
        <score-partwise><part-list><score-part id="P1"><part-name>x</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions></attributes>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>whole</type></note></measure>
        <measure number="2"><attributes><measure-style><measure-repeat type="start" slashes="1">1</measure-repeat></measure-style></attributes>
        <note><rest measure="yes"/><duration>4</duration></note></measure></part>
        </score-partwise>
        """
        let score = try MusicXMLParser.parse(data: Data(xml.utf8))
        #expect(score.parts[0].measures[1].measureRepeatSlashes == 1)
        #expect(ScorePlaybackBuilder.build(score: score).events.map(\.startQuarter) == [0, 4])
    }

    // MARK: Newly parsed notation

    @Test func multipleRestTimeSymbolModeCueNoteheadAndLinesAreRead() throws {
        let xml = """
        <?xml version="1.0"?>
        <score-partwise><part-list><score-part id="P1"><part-name>x</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions>
        <key><fifths>-3</fifths><mode>minor</mode></key><time symbol="cut"><beats>2</beats><beat-type>2</beat-type></time>
        <measure-style><multiple-rest>8</multiple-rest></measure-style></attributes>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><notehead>x</notehead>
        <notations><ornaments><wavy-line type="start"/><tremolo type="start">2</tremolo></ornaments></notations></note>
        <note><cue/><pitch><step>D</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type>
        <notations><ornaments><wavy-line type="stop"/><tremolo type="stop">2</tremolo></ornaments></notations></note></measure></part>
        </score-partwise>
        """
        let measure = try #require(MusicXMLParser.parse(data: Data(xml.utf8)).parts.first?.measures.first)
        #expect(measure.keyIsMinor)
        #expect(measure.timeSymbol == .cut)
        #expect(measure.multipleRestCount == 8)
        #expect(measure.notes[0].notehead == .x)
        #expect(measure.notes[0].wavyLineStarts && measure.notes[0].twoNoteTremoloStarts)
        #expect(measure.notes[0].twoNoteTremoloSlashes == 2)
        #expect(measure.notes[1].isCue)
        #expect(measure.notes[1].wavyLineStops && measure.notes[1].twoNoteTremoloStops)
    }

    @Test func newNotationIsDrawn() throws {
        let xml = """
        <?xml version="1.0"?>
        <score-partwise><part-list><score-part id="P1"><part-name>x</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions><time symbol="common"><beats>4</beats><beat-type>4</beat-type></time>
        <measure-style><multiple-rest>4</multiple-rest></measure-style></attributes>
        <note><pitch><step>C</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type><notehead>x</notehead>
        <notations><ornaments><trill-mark/><wavy-line type="start"/></ornaments></notations></note>
        <note><pitch><step>D</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type>
        <notations><ornaments><wavy-line type="stop"/></ornaments></notations></note>
        <note><rest/><duration>2</duration></note></measure>
        <measure number="2"><attributes><measure-style><measure-repeat type="start" slashes="1">1</measure-repeat></measure-style></attributes>
        <note><rest measure="yes"/><duration>4</duration></note></measure></part>
        </score-partwise>
        """
        let layout = ScoreLayoutEngine.layout(score: try MusicXMLParser.parse(data: Data(xml.utf8)))
        let codepoints = layout.glyphs.map(\.codepoint)
        #expect(codepoints.contains(SMuFL.timeSigCommon))
        #expect(layout.notes.first?.glyph.codepoint == SMuFL.noteheadXBlack)
        #expect(codepoints.contains(SMuFL.repeatOneBar))
        #expect(codepoints.contains(SMuFL.trillWiggle))
        #expect(layout.texts.contains { $0.text == "4" })
    }
}
