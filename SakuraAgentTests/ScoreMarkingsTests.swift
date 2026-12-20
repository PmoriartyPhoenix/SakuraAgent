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

    // MARK: More notations (articulations and the rest)

    @Test func articulationsFingeringAndTremoloAreRead() throws {
        let body = note(extra: "<notations><articulations><staccato/><accent/></articulations><technical><fingering>3</fingering></technical></notations>")
            + note(extra: "<notations><articulations><strong-accent/><tenuto/><breath-mark/></articulations><arpeggiate/><ornaments><tremolo type=\"single\">2</tremolo></ornaments></notations>")
        let notes = try #require(score(body).parts.first?.measures.first?.notes)
        #expect(notes[0].articulations == [.staccato, .accent])
        #expect(notes[0].fingering == "3")
        #expect(notes[1].articulations == [.marcato, .tenuto, .breathMark])
        #expect(notes[1].isArpeggiated)
        #expect(notes[1].tremoloSlashes == 2)
    }

    @Test func wordsTempoRehearsalAndSignsAreRead() throws {
        let body = """
        <direction><direction-type><rehearsal>B</rehearsal></direction-type></direction>
        <direction><direction-type><words>dolce</words></direction-type></direction>
        <direction><direction-type><metronome><beat-unit>quarter</beat-unit><per-minute>96</per-minute></metronome></direction-type></direction>
        <direction><direction-type><segno/></direction-type></direction>
        <direction><direction-type><coda/></direction-type></direction>
        \(note())
        """
        let kinds = try #require(score(body).parts.first?.measures.first?.directions.map(\.kind))
        #expect(kinds == [.rehearsal("B"), .words("dolce"), .metronome("\u{2669} = 96"), .segno, .coda])
    }

    @Test func graceSlashAndBarStyleAreRead() throws {
        let body = "<note><grace slash=\"yes\"/><pitch><step>D</step><octave>5</octave></pitch><type>eighth</type></note>"
            + note() + "<barline location=\"right\"><bar-style>light-light</bar-style></barline>"
        let measure = try #require(score(body).parts.first?.measures.first)
        #expect(measure.notes.first?.isSlashedGrace == true)
        #expect(measure.notes.last?.isSlashedGrace == false)
        #expect(measure.endBarStyle == .double)
    }

    @Test func articulationsAreDrawnOnTheNoteheadSide() throws {
        // C5 is above the middle line, so its stem points down and the articulation goes above the head.
        let body = note(extra: "<notations><articulations><staccato/></articulations></notations>")
        let layout = ScoreLayoutEngine.layout(score: try score(body))
        let head = try #require(layout.notes.first)
        let dot = try #require(layout.glyphs.first { $0.codepoint == SMuFL.staccatoAbove })
        // Glyphs are drawn with y flipped, so a smaller y is higher on the page.
        #expect(dot.y < head.centerY)
    }

    @Test func fingeringTremoloArpeggioAndGraceSlashProduceMarks() throws {
        let body = """
        <note><grace slash="yes"/><pitch><step>D</step><octave>5</octave></pitch><type>eighth</type></note>
        \(note(extra: "<notations><technical><fingering>2</fingering></technical></notations>"))
        \(note("E", extra: "<notations><arpeggiate/></notations>").replacingOccurrences(of: "<note>", with: "<note><chord/>"))
        \(note("G", octave: 4, extra: "<notations><ornaments><tremolo type=\"single\">3</tremolo></ornaments></notations>"))
        """
        let layout = ScoreLayoutEngine.layout(score: try score(body))
        #expect(layout.texts.contains { $0.text == "2" })
        #expect(layout.glyphs.contains { $0.codepoint == SMuFL.arpeggioSegment })
        #expect(layout.glyphs.contains { $0.codepoint == SMuFL.tremoloOne + 2 })
        // The grace-note slash is a marking line.
        #expect(!layout.markingLines.isEmpty)
    }

    @Test func glissandoJoinsTwoNotesWithALine() throws {
        let body = note(extra: "<notations><glissando type=\"start\"/></notations>")
            + note("G", extra: "<notations><glissando type=\"stop\"/></notations>")
        let layout = ScoreLayoutEngine.layout(score: try score(body))
        #expect(layout.markingLines.count == 1)
    }

    @Test func wordsAtOneSpotDoNotOverlap() throws {
        let body = """
        <direction><direction-type><rehearsal>A</rehearsal></direction-type></direction>
        <direction><direction-type><words>Allegro</words></direction-type></direction>
        \(note())
        """
        let texts = ScoreLayoutEngine.layout(score: try score(body)).texts.filter { $0.text == "A" || $0.text == "Allegro" }
        #expect(texts.count == 2)
        #expect(texts[1].x > texts[0].x + 0.5)
    }

    // MARK: Pedal lines, two-note tremolo, multi-measure rests

    @Test func pedalDrawsALineBetweenPedAndTheStar() throws {
        let body = """
        <direction><direction-type><pedal type="start"/></direction-type></direction>
        \(note()) \(note()) \(note())
        <direction><direction-type><pedal type="stop"/></direction-type></direction>
        """
        let layout = ScoreLayoutEngine.layout(score: try score(body))
        #expect(layout.markingLines.count == 1)
        let line = try #require(layout.markingLines.first)
        #expect(line.endX > line.startX + 2)
        #expect(line.startY == line.endY)
    }

    @Test func pedalChangeAddsANotchAndKeepsOneLine() throws {
        let body = """
        <direction><direction-type><pedal type="start"/></direction-type></direction>
        \(note()) \(note())
        <direction><direction-type><pedal type="change"/></direction-type></direction>
        \(note()) \(note())
        <direction><direction-type><pedal type="stop"/></direction-type></direction>
        """
        let layout = ScoreLayoutEngine.layout(score: try score(body))
        // One long line plus the two strokes of the "^".
        #expect(layout.markingLines.count == 3)
    }

    @Test func twoNoteTremoloDrawsSlashesBetweenTheStems() throws {
        let body = note("C", octave: 4, duration: 12, extra: "<notations><ornaments><tremolo type=\"start\">3</tremolo></ornaments></notations>").replacingOccurrences(of: "<type>quarter</type>", with: "<type>half</type>")
            + note("G", octave: 4, duration: 12, extra: "<notations><ornaments><tremolo type=\"stop\">3</tremolo></ornaments></notations>").replacingOccurrences(of: "<type>quarter</type>", with: "<type>half</type>")
        let layout = ScoreLayoutEngine.layout(score: try score(body))
        #expect(layout.beams.count == 3)
        let first = try #require(layout.beams.first)
        #expect(first.endX > first.startX)
    }

    @Test func emptyMeasuresAfterAMultipleRestAreMergedIntoOneBar() throws {
        func measure(_ number: Int, style: String = "") -> String {
            "<measure number=\"\(number)\">" + (number == 1 ? "<attributes><divisions>1</divisions></attributes>" : "") + style
                + "<note><rest measure=\"yes\"/><duration>4</duration></note></measure>"
        }
        let xml = """
        <?xml version="1.0"?>
        <score-partwise><part-list><score-part id="P1"><part-name>x</part-name></score-part></part-list>
        <part id="P1">\(measure(1, style: "<attributes><measure-style><multiple-rest>3</multiple-rest></measure-style></attributes>"))\(measure(2))\(measure(3))\(measure(4))</part>
        </score-partwise>
        """
        let layout = ScoreLayoutEngine.layout(score: try MusicXMLParser.parse(data: Data(xml.utf8)))
        #expect(layout.texts.contains { $0.text == "3" })
        // A thick bar and its two end ticks; no separate rests for the folded measures.
        #expect(layout.markingLines.contains { $0.thickness > 0.5 })
        #expect(layout.notes.count == 1)
    }
}
