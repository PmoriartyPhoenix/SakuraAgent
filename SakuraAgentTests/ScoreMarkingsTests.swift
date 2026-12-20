import Testing
import Foundation
@testable import SakuraAgent

struct ScoreMarkingsTests {
    /// A one-staff piece: `body` goes inside measure 1 (divisions = 6 per quarter, 4/4).
    private func score(_ body: String, measures: Int = 1) throws -> MusicScore {
        let measureXML = (1...measures).map { number in
            "<measure number=\"\(number)\">" + (number == 1 ? "<attributes><divisions>6</divisions></attributes>" : "") + body + "</measure>"
        }.joined()
        let xml = """
        <?xml version="1.0"?>
        <score-partwise>
        <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1">\(measureXML)</part>
        </score-partwise>
        """
        return try MusicXMLParser.parse(data: Data(xml.utf8))
    }

    private func note(_ step: String = "C", octave: Int = 5, duration: Int = 6, type: String = "quarter", extra: String = "") -> String {
        "<note><pitch><step>\(step)</step><octave>\(octave)</octave></pitch><duration>\(duration)</duration><type>\(type)</type>\(extra)</note>"
    }

    // MARK: Parsing

    @Test func ornamentsAndFermatasAreRead() throws {
        let body = note(extra: "<notations><ornaments><trill-mark/></ornaments><fermata/></notations>")
            + note(extra: "<notations><ornaments><mordent/></ornaments></notations>")
        let notes = try #require(score(body).parts.first?.measures.first?.notes)
        #expect(notes[0].ornaments == [.trill, .fermata])
        #expect(notes[1].ornaments == [.mordent])
    }

    @Test func dynamicsPedalAndHairpinsAreReadWithTheirPositions() throws {
        let body = """
        <direction><direction-type><dynamics><mf/></dynamics></direction-type><staff>1</staff></direction>
        \(note())
        <direction><direction-type><wedge type="crescendo"/></direction-type></direction>
        \(note())
        <direction><direction-type><pedal type="start"/></direction-type><staff>2</staff></direction>
        <direction><direction-type><wedge type="stop"/></direction-type></direction>
        """
        let directions = try #require(score(body).parts.first?.measures.first?.directions)
        #expect(directions.map(\.kind) == [.dynamic("mf"), .wedgeStart(isCrescendo: true), .pedalStart, .wedgeStop])
        #expect(directions.map(\.startDivision) == [0, 6, 12, 12])
        #expect(directions[2].staffNumber == 2)
    }

    @Test func octaveBracketMovesWrittenNotesUntilItStops() throws {
        let body = """
        <direction><direction-type><octave-shift type="down" size="8"/></direction-type></direction>
        \(note(octave: 6))
        <direction><direction-type><octave-shift type="stop" size="8"/></direction-type></direction>
        \(note(octave: 6))
        """
        let measure = try #require(score(body).parts.first?.measures.first)
        #expect(measure.notes.map(\.writtenOctaveOffset) == [-1, 0])
        #expect(measure.directions.first?.kind == .octaveShiftStart(label: "8va", octaveOffset: -1))
    }

    @Test func octaveBracketCarriesIntoTheNextMeasure() throws {
        let first = """
        <direction><direction-type><octave-shift type="up" size="8"/></direction-type></direction>
        \(note(octave: 2))
        """
        let xml = """
        <?xml version="1.0"?>
        <score-partwise>
        <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>6</divisions></attributes>\(first)</measure>
        <measure number="2">\(note(octave: 2))</measure></part>
        </score-partwise>
        """
        let measures = try #require(MusicXMLParser.parse(data: Data(xml.utf8)).parts.first?.measures)
        #expect(measures[1].notes.first?.writtenOctaveOffset == 1)
    }

    // MARK: Layout

    @Test func octaveBracketRedrawsTheNoteAnOctaveLower() throws {
        let plain = try score(note(octave: 6))
        let bracketed = try score("""
        <direction><direction-type><octave-shift type="down" size="8"/></direction-type></direction>
        \(note(octave: 6))
        """)
        let plainY = try #require(ScoreLayoutEngine.layout(score: plain).notes.first?.centerY)
        let bracketedY = try #require(ScoreLayoutEngine.layout(score: bracketed).notes.first?.centerY)
        // An octave is 3.5 staff spaces; lower on the page is a larger y.
        #expect(abs((bracketedY - plainY) - 3.5) < 0.01)
    }

    @Test func beamedTripletGetsOnlyANumber() throws {
        func triplet(_ step: String) -> String {
            note(step, duration: 2, type: "eighth", extra: "<time-modification><actual-notes>3</actual-notes><normal-notes>2</normal-notes></time-modification>")
        }
        // Three triplet eighths fill one beat (6 divisions), so they beam together.
        let body = triplet("C") + triplet("D") + triplet("E") + note(duration: 18, type: "half", extra: "<dot/>")
        let layout = ScoreLayoutEngine.layout(score: try score(body))
        // Beamed triplet: just the number, no bracket lines.
        #expect(layout.glyphs.contains { $0.codepoint == SMuFL.tupletZero + 3 })
        #expect(layout.markingLines.isEmpty)
    }

    @Test func unbeamedTripletDrawsBracketLines() throws {
        func triplet(_ step: String) -> String {
            note(step, duration: 4, type: "quarter", extra: "<time-modification><actual-notes>3</actual-notes><normal-notes>2</normal-notes></time-modification>")
        }
        let layout = ScoreLayoutEngine.layout(score: try score(triplet("C") + triplet("D") + triplet("E")))
        #expect(layout.glyphs.contains { $0.codepoint == SMuFL.tupletZero + 3 })
        // Two bracket halves and two end hooks.
        #expect(layout.markingLines.count == 4)
    }

    @Test func ornamentsDynamicsAndPedalAreDrawn() throws {
        let body = """
        <direction><direction-type><dynamics><p/></dynamics></direction-type></direction>
        \(note(extra: "<notations><ornaments><trill-mark/></ornaments></notations>"))
        <direction><direction-type><pedal type="start"/></direction-type></direction>
        \(note())
        <direction><direction-type><pedal type="stop"/></direction-type></direction>
        """
        let codepoints = Set(ScoreLayoutEngine.layout(score: try score(body)).glyphs.map(\.codepoint))
        #expect(codepoints.contains(SMuFL.ornamentTrill))
        #expect(codepoints.contains(SMuFL.dynamicCodepoints["p"] ?? 0))
        #expect(codepoints.contains(SMuFL.pedalMark))
        #expect(codepoints.contains(SMuFL.pedalUp))
    }

    @Test func hairpinAcrossMeasuresIsOnePairOfLines() throws {
        let xml = """
        <?xml version="1.0"?>
        <score-partwise>
        <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>6</divisions></attributes>
        <direction><direction-type><wedge type="crescendo"/></direction-type></direction>\(note())</measure>
        <measure number="2">\(note())<direction><direction-type><wedge type="stop"/></direction-type></direction></measure></part>
        </score-partwise>
        """
        let layout = ScoreLayoutEngine.layout(score: try MusicXMLParser.parse(data: Data(xml.utf8)))
        #expect(layout.markingLines.count == 2)
        // A crescendo opens to the right: the two lines end farther apart than they start.
        let lines = layout.markingLines
        let startGap = abs(lines[0].startY - lines[1].startY)
        let endGap = abs(lines[0].endY - lines[1].endY)
        #expect(endGap > startGap)
    }

    @Test func unfinishedHairpinStillDraws() throws {
        let body = "<direction><direction-type><wedge type=\"diminuendo\"/></direction-type></direction>" + note()
        let layout = ScoreLayoutEngine.layout(score: try score(body))
        #expect(layout.markingLines.count == 2)
    }
}
