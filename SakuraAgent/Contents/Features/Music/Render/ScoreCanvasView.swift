import SwiftUI

/// How a note is shown while she plays or edits. Color is never the only
/// cue: hits add a check mark and misses a cross.
nonisolated enum NoteHighlight: Equatable, Sendable {
    /// Played correctly: blue with a check mark.
    case hit
    /// Wrong or missing: red with a cross.
    case missed
    /// Right note but too late (or too early): red with a cross.
    case late
    /// The note being edited or hovered.
    case selected

    var showsCheckMark: Bool { self == .hit }
    var showsCross: Bool { self == .missed || self == .late }

    var color: Color {
        switch self {
        case .hit: return .blue
        case .missed, .late: return .red
        case .selected: return .accentColor
        }
    }
}

/// A semi-transparent red note showing what she actually played, next to the note the score asks for.
nonisolated struct GhostNote: Equatable, Sendable {
    /// The written note this ghost belongs to.
    let noteID: ScoreNoteID
    /// How many semitones above (+) or below (-) the written note she played.
    let semitonesFromExpected: Int
    /// "late" or "early" when the pitch was right but the time was not.
    let timingLabel: String?

    /// The steps of the staff (lines and spaces) a semitone change moves, using the major scale's spelling.
    private static let stepOfPitchClass = [0, 0, 1, 1, 2, 3, 3, 4, 4, 5, 5, 6]

    /// Staff spaces to move up (negative y) for this many semitones from a given sounding note.
    static func staffSpacesUp(from expectedMidi: Int, semitones: Int) -> Double {
        func position(_ midi: Int) -> Int { (midi / 12) * 7 + stepOfPitchClass[((midi % 12) + 12) % 12] }
        return Double(position(expectedMidi + semitones) - position(expectedMidi)) * 0.5
    }
}

/// A moving position marker: this far into a measure.
nonisolated struct ScoreCursor: Equatable, Sendable {
    let measureIndex: Int
    let quarterOffset: Double
}

/// Draws a laid-out score with a SwiftUI `Canvas`: Bravura glyphs for the
/// music symbols, strokes for lines and beams. Notes can be colored (Play
/// Along), tapped (Learn to Write) and followed by a cursor.
struct ScoreCanvasView: View {
    let layout: ScoreLayout
    /// Points per staff space (the gap between two staff lines).
    var staffSpace: CGFloat = 9
    var noteHighlights: [ScoreNoteID: NoteHighlight] = [:]
    /// Ghost notes with the sounding MIDI note the score expected, so the ghost can be placed on the staff.
    var ghostNotes: [(ghost: GhostNote, expectedMidi: Int)] = []
    var cursor: ScoreCursor?
    var onNoteTapped: ((ScoreNoteID) -> Void)?
    /// Learn to Write: a tap on empty page, the pointer moving, or something dropped (all in layout coordinates).
    var onPointTapped: ((CGPoint) -> Void)?
    var onHover: ((CGPoint?) -> Void)?
    var onDropText: ((String, CGPoint) -> Bool)?
    /// A small label drawn beside the pointer, such as the note name that would be placed.
    var previewLabel: (point: CGPoint, text: String)?

    var body: some View {
        let space = staffSpace
        Canvas { context, _ in
            draw(layout: layout, in: &context, space: space)
        }
        .frame(width: (layout.width + ScoreLayout.leftMargin) * space, height: layout.height * space)
        .contentShape(Rectangle())
        .onTapGesture { location in
            let point = CGPoint(x: location.x / space - ScoreLayout.leftMargin, y: location.y / space)
            if let noteID = layout.noteID(at: point) { onNoteTapped?(noteID) } else { onPointTapped?(point) }
        }
        .onContinuousHover { phase in
            guard let onHover else { return }
            switch phase {
            case .active(let location): onHover(CGPoint(x: location.x / space - ScoreLayout.leftMargin, y: location.y / space))
            case .ended: onHover(nil)
            }
        }
        .dropDestination(for: String.self) { items, location in
            guard let text = items.first, let onDropText else { return false }
            return onDropText(text, CGPoint(x: location.x / space - ScoreLayout.leftMargin, y: location.y / space))
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Sheet music"))
        .accessibilityChildren {
            ForEach(layout.notes.indices, id: \.self) { index in
                Text(layout.notes[index].accessibilityDescription)
            }
        }
    }

    // MARK: Drawing

    private func draw(layout: ScoreLayout, in context: inout GraphicsContext, space: CGFloat) {
        let ink = Color.primary
        // Leave room on the left for braces.
        context.translateBy(x: ScoreLayout.leftMargin * space, y: 0)

        for line in layout.staffLines { stroke(line, in: &context, space: space, color: ink.opacity(0.85)) }
        for line in layout.barlines { stroke(line, in: &context, space: space, color: ink) }
        for line in layout.stems { stroke(line, in: &context, space: space, color: ink) }
        for line in layout.endingBrackets { stroke(line, in: &context, space: space, color: ink) }
        for line in layout.markingLines { stroke(line, in: &context, space: space, color: ink) }
        for glyph in layout.glyphs { draw(glyph, in: &context, space: space, color: ink) }
        for beam in layout.beams { fill(beam, in: &context, space: space, color: ink) }
        for arc in layout.arcs { fill(arc, in: &context, space: space, color: ink) }

        for dot in layout.repeatDots {
            let radius = 0.25 * space
            let rect = CGRect(x: dot.x * space - radius, y: dot.y * space - radius, width: radius * 2, height: radius * 2)
            context.fill(Path(ellipseIn: rect), with: .color(ink))
        }
        for brace in layout.braces { drawBrace(brace, in: &context, space: space, color: ink) }
        for text in layout.texts {
            var label = Text(text.text).font(.system(size: text.size * space, weight: text.style == .bold ? .bold : .regular, design: .serif))
            if text.style == .italic { label = label.italic() }
            context.draw(
                label.foregroundStyle(ink),
                at: CGPoint(x: text.x * space, y: text.y * space), anchor: .bottomLeading
            )
        }

        for note in layout.notes {
            let color = noteHighlights[note.id]?.color ?? ink
            for ledger in note.ledgerLines { stroke(ledger, in: &context, space: space, color: ink) }
            draw(note.glyph, in: &context, space: space, color: color)
            if let accidental = note.accidental { draw(accidental, in: &context, space: space, color: color) }
            for dot in note.dots { draw(dot, in: &context, space: space, color: color) }
            if let highlight = noteHighlights[note.id] { drawMarker(for: highlight, at: note, in: &context, space: space) }
        }

        for item in ghostNotes {
            guard let note = layout.notes.first(where: { $0.id == item.ghost.noteID }) else { continue }
            let shift = -GhostNote.staffSpacesUp(from: item.expectedMidi, semitones: item.ghost.semitonesFromExpected)
            var glyph = note.glyph
            glyph = PlacedGlyph(codepoint: glyph.codepoint, x: glyph.x + 1.4, y: glyph.y + shift, scale: glyph.scale)
            draw(glyph, in: &context, space: space, color: Color.red.opacity(0.4))
            if let label = item.ghost.timingLabel {
                context.draw(
                    Text(label).font(.system(size: 1.1 * space)).foregroundStyle(Color.red),
                    at: CGPoint(x: (note.centerX + 1.4) * space, y: (note.centerY + shift + 1.8) * space), anchor: .center
                )
            }
        }

        if let preview = previewLabel {
            context.draw(
                Text(preview.text).font(.system(size: 1.5 * space, weight: .semibold)).foregroundStyle(Color.accentColor),
                at: CGPoint(x: (preview.point.x + 1.2) * space, y: (preview.point.y - 1.6) * space), anchor: .leading
            )
        }

        if let cursor, let position = layout.position(ofMeasure: cursor.measureIndex, quarterOffset: cursor.quarterOffset),
           layout.systems.indices.contains(position.systemIndex) {
            let system = layout.systems[position.systemIndex]
            var line = Path()
            line.move(to: CGPoint(x: (position.x - 0.5) * space, y: (system.topY - 2) * space))
            line.addLine(to: CGPoint(x: (position.x - 0.5) * space, y: (system.bottomY + 2) * space))
            context.stroke(line, with: .color(.accentColor.opacity(0.7)), lineWidth: max(2, 0.3 * space))
        }
    }

    private func stroke(_ line: PlacedLine, in context: inout GraphicsContext, space: CGFloat, color: Color) {
        var path = Path()
        path.move(to: CGPoint(x: line.startX * space, y: line.startY * space))
        path.addLine(to: CGPoint(x: line.endX * space, y: line.endY * space))
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: max(0.5, line.thickness * space), lineCap: .butt))
    }

    /// A music-font glyph with its baseline origin at the glyph's x and y.
    private func draw(_ glyph: PlacedGlyph, in context: inout GraphicsContext, space: CGFloat, color: Color) {
        guard let outline = MusicFontGlyphs.shared.path(for: glyph.codepoint) else { return }
        // The font's y axis points up; the canvas's points down.
        let transform = CGAffineTransform(translationX: glyph.x * space, y: glyph.y * space)
            .scaledBy(x: space * glyph.scale, y: -space * glyph.scale)
        context.fill(Path(outline).applying(transform), with: .color(color))
    }

    private func fill(_ beam: PlacedBeam, in context: inout GraphicsContext, space: CGFloat, color: Color) {
        let half = beam.thickness / 2
        var path = Path()
        path.move(to: CGPoint(x: beam.startX * space, y: (beam.startY - half) * space))
        path.addLine(to: CGPoint(x: beam.endX * space, y: (beam.endY - half) * space))
        path.addLine(to: CGPoint(x: beam.endX * space, y: (beam.endY + half) * space))
        path.addLine(to: CGPoint(x: beam.startX * space, y: (beam.startY + half) * space))
        path.closeSubpath()
        context.fill(path, with: .color(color))
    }

    /// A tie or slur as a thin crescent: an outer curve and a slightly flatter inner one.
    private func fill(_ arc: PlacedArc, in context: inout GraphicsContext, space: CGFloat, color: Color) {
        let middleX = (arc.startX + arc.endX) / 2
        let middleY = (arc.startY + arc.endY) / 2
        let direction: Double = arc.bulge >= 0 ? 1 : -1
        let thickness = arc.isTie ? 0.25 : 0.3
        // A quadratic curve peaks halfway to its control point, so double the offset.
        let outerControl = CGPoint(x: middleX * space, y: (middleY + arc.bulge * 2) * space)
        let innerControl = CGPoint(x: middleX * space, y: (middleY + (arc.bulge - direction * thickness) * 2) * space)
        var path = Path()
        path.move(to: CGPoint(x: arc.startX * space, y: arc.startY * space))
        path.addQuadCurve(to: CGPoint(x: arc.endX * space, y: arc.endY * space), control: outerControl)
        path.addQuadCurve(to: CGPoint(x: arc.startX * space, y: arc.startY * space), control: innerControl)
        context.fill(path, with: .color(color))
    }

    /// A brace stretched to the height of a grand staff.
    private func drawBrace(_ brace: (x: Double, top: Double, bottom: Double), in context: inout GraphicsContext, space: CGFloat, color: Color) {
        guard let outline = MusicFontGlyphs.shared.path(for: SMuFL.brace) else { return }
        let bounds = outline.boundingBoxOfPath
        guard bounds.height > 0 else { return }
        let targetHeight = (brace.bottom - brace.top) * space
        let verticalScale = targetHeight / bounds.height
        // Flip y, stretch the glyph's own height to the target, then move its top-left to the brace position.
        var transform = CGAffineTransform(translationX: brace.x * space, y: brace.top * space)
        transform = transform.scaledBy(x: space * 2.2, y: -verticalScale)
        transform = transform.translatedBy(x: -bounds.minX, y: -bounds.maxY)
        context.fill(Path(outline).applying(transform), with: .color(color))
    }

    /// A check mark or cross above the note, so color is never the only signal.
    private func drawMarker(for highlight: NoteHighlight, at note: PlacedNote, in context: inout GraphicsContext, space: CGFloat) {
        let symbol: String
        if highlight.showsCheckMark {
            symbol = "✓"
        } else if highlight.showsCross {
            symbol = "✕"
        } else {
            return
        }
        context.draw(
            Text(symbol).font(.system(size: 1.6 * space, weight: .bold)).foregroundStyle(highlight.color),
            at: CGPoint(x: note.centerX * space, y: (note.centerY - 2.2) * space), anchor: .center
        )
    }
}

/// A scrolling page: title and composer above the music, laid out to the
/// available width. The layout is computed off the main thread and redone
/// when the score or the width changes.
struct ScoreSheetView: View {
    let score: MusicScore
    var staffSpace: CGFloat = 9
    var noteHighlights: [ScoreNoteID: NoteHighlight] = [:]
    var ghostNotes: [(ghost: GhostNote, expectedMidi: Int)] = []
    var cursor: ScoreCursor?
    var onNoteTapped: ((ScoreNoteID) -> Void)?
    /// Learn to Write: pointing at, tapping, or dropping on a staff. Each gets the staff spot found.
    var onPlacementTap: ((PlacementTarget) -> Void)?
    var onPlacementDrop: ((String, PlacementTarget) -> Bool)?
    /// The text to show beside the pointer for a spot (the note that would be placed).
    var previewText: ((PlacementTarget) -> String?)?

    @State private var layout = ScoreLayout.empty
    @State private var hoverPoint: CGPoint?
    @State private var laidOutWidth: CGFloat = 0
    private let horizontalMargin: CGFloat = 24

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 4) {
                    if !score.title.isEmpty {
                        Text(score.title).font(.title.weight(.semibold)).multilineTextAlignment(.center)
                    }
                    if !score.composer.isEmpty {
                        Text(score.composer).font(.headline).foregroundStyle(.secondary)
                    }
                    if MusicFontGlyphs.shared.isAvailable {
                        ScoreCanvasView(
                            layout: layout, staffSpace: staffSpace, noteHighlights: noteHighlights, ghostNotes: ghostNotes,
                            cursor: cursor, onNoteTapped: onNoteTapped,
                            onPointTapped: onPlacementTap == nil ? nil : { point in
                                if let target = layout.placementTarget(at: point) { onPlacementTap?(target) }
                            },
                            onHover: previewText == nil ? nil : { hoverPoint = $0 },
                            onDropText: onPlacementDrop == nil ? nil : { text, point in
                                guard let target = layout.placementTarget(at: point) else { return false }
                                return onPlacementDrop?(text, target) ?? false
                            },
                            previewLabel: previewLabel()
                        )
                        .padding(.top, 12)
                    } else {
                        ContentUnavailableView("The music font is missing", systemImage: "music.note")
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
            }
            .task(id: LayoutRequest(width: geometry.size.width, scoreTitle: score.title, measureCount: score.measureCount)) {
                await updateLayout(forViewWidth: geometry.size.width)
            }
            .onChange(of: score) {
                Task { await updateLayout(forViewWidth: geometry.size.width) }
            }
        }
    }

    private func previewLabel() -> (point: CGPoint, text: String)? {
        guard let point = hoverPoint, let target = layout.placementTarget(at: point), let text = previewText?(target) else { return nil }
        return (point, text)
    }

    private struct LayoutRequest: Hashable {
        let width: CGFloat
        let scoreTitle: String
        let measureCount: Int
    }

    private func updateLayout(forViewWidth viewWidth: CGFloat) async {
        var options = ScoreLayoutOptions()
        options.availableWidth = max(30, Double((viewWidth - horizontalMargin * 2) / staffSpace) - ScoreLayout.leftMargin)
        let scoreToLayOut = score
        let newLayout = await Task.detached(priority: .userInitiated) {
            ScoreLayoutEngine.layout(score: scoreToLayOut, options: options)
        }.value
        layout = newLayout
        laidOutWidth = viewWidth
    }
}

#Preview("Für Elise") {
    FurElisePreviewHost()
        .frame(width: 900, height: 700)
}

#Preview("Ode to Joy (piano)") {
    FurElisePreviewHost(sampleIndex: 1)
        .frame(width: 800, height: 520)
}

#Preview("Ode to Joy (clarinet)") {
    FurElisePreviewHost(sampleIndex: 2)
        .frame(width: 800, height: 420)
}

/// Loads the bundled Für Elise for the preview.
private struct FurElisePreviewHost: View {
    var sampleIndex = 0
    @State private var score: MusicScore?

    var body: some View {
        Group {
            if let score {
                ScoreSheetView(score: score)
            } else {
                ProgressView()
            }
        }
        .task {
            score = try? await BundledSampleScores.load(BundledSampleScores.all[sampleIndex])
        }
    }
}

#Preview("Markings") {
    ScoreSheetView(score: MarkingsPreviewScore.make())
        .frame(width: 700, height: 420)
}

/// A short made-up piece that shows ornaments, tuplets, dynamics, pedal, hairpins and an 8va bracket.
private enum MarkingsPreviewScore {
    static func make() -> MusicScore {
        func note(_ step: String, _ octave: Int, _ duration: Int, _ type: String, _ extra: String = "") -> String {
            "<note><pitch><step>\(step)</step><octave>\(octave)</octave></pitch><duration>\(duration)</duration><type>\(type)</type>\(extra)</note>"
        }
        let triplet = "<time-modification><actual-notes>3</actual-notes><normal-notes>2</normal-notes></time-modification>"
        let xml = """
        <?xml version="1.0"?>
        <score-partwise><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1">
        <measure number="1"><attributes><divisions>6</divisions><staves>2</staves>
        <clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        <direction><direction-type><dynamics><mf/></dynamics></direction-type><staff>1</staff></direction>
        \(note("E", 5, 6, "quarter", "<notations><ornaments><trill-mark/></ornaments></notations>"))
        \(note("D", 5, 6, "quarter", "<notations><ornaments><mordent/></ornaments></notations>"))
        \(note("C", 5, 6, "quarter", "<notations><ornaments><turn/></ornaments></notations>"))
        \(note("B", 4, 6, "quarter", "<notations><fermata/></notations>"))
        <backup><duration>24</duration></backup>
        <direction><direction-type><pedal type="start"/></direction-type><staff>2</staff></direction>
        \(note("C", 3, 24, "whole").replacingOccurrences(of: "<type>whole</type>", with: "<type>whole</type><staff>2</staff>"))
        <direction><direction-type><pedal type="stop"/></direction-type><staff>2</staff></direction>
        </measure>
        <measure number="2">
        <direction><direction-type><wedge type="crescendo"/></direction-type><staff>1</staff></direction>
        \(note("C", 5, 4, "quarter", triplet)) \(note("D", 5, 4, "quarter", triplet)) \(note("E", 5, 4, "quarter", triplet))
        \(note("F", 5, 2, "eighth", triplet)) \(note("E", 5, 2, "eighth", triplet)) \(note("D", 5, 2, "eighth", triplet))
        <direction><direction-type><wedge type="stop"/></direction-type><staff>1</staff></direction>
        <direction><direction-type><dynamics><ff/></dynamics></direction-type><staff>1</staff></direction>
        \(note("C", 5, 6, "quarter"))
        </measure>
        <measure number="3">
        <direction><direction-type><octave-shift type="down" size="8"/></direction-type><staff>1</staff></direction>
        \(note("C", 6, 6, "quarter")) \(note("E", 6, 6, "quarter")) \(note("G", 6, 6, "quarter"))
        <direction><direction-type><octave-shift type="stop" size="8"/></direction-type><staff>1</staff></direction>
        \(note("C", 5, 6, "quarter"))
        </measure>
        </part></score-partwise>
        """
        return (try? MusicXMLParser.parse(data: Data(xml.utf8))) ?? MusicScore(title: "", composer: "", parts: [])
    }
}

#Preview("Notations") {
    ScoreSheetView(score: NotationsPreviewScore.make())
        .frame(width: 760, height: 520)
}

/// A made-up piece showing articulations, finger numbers, arpeggio, tremolo, grace slash, breath mark, glissando and text marks.
private enum NotationsPreviewScore {
    static func make() -> MusicScore {
        func note(_ step: String, _ octave: Int, _ duration: Int = 6, _ type: String = "quarter", _ extra: String = "", chord: Bool = false) -> String {
            "<note>\(chord ? "<chord/>" : "")<pitch><step>\(step)</step><octave>\(octave)</octave></pitch><duration>\(duration)</duration><type>\(type)</type>\(extra)</note>"
        }
        func notations(_ inner: String) -> String { "<notations>\(inner)</notations>" }
        let xml = """
        <?xml version="1.0"?>
        <score-partwise><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1">
        <measure number="1"><attributes><divisions>6</divisions></attributes>
        <direction><direction-type><rehearsal>A</rehearsal></direction-type></direction>
        <direction><direction-type><words>Allegro</words></direction-type><sound tempo="120"/></direction>
        <direction><direction-type><metronome><beat-unit>quarter</beat-unit><per-minute>120</per-minute></metronome></direction-type></direction>
        \(note("C", 5, 6, "quarter", notations("<articulations><staccato/></articulations><technical><fingering>1</fingering></technical>")))
        \(note("D", 5, 6, "quarter", notations("<articulations><accent/></articulations>")))
        \(note("E", 5, 6, "quarter", notations("<articulations><tenuto/></articulations>")))
        \(note("F", 5, 6, "quarter", notations("<articulations><strong-accent/><staccatissimo/></articulations>")))
        </measure>
        <measure number="2">
        <direction><direction-type><words>dolce</words></direction-type></direction>
        \(note("C", 5, 6, "quarter", notations("<arpeggiate/>")))
        \(note("E", 5, 6, "quarter", notations("<arpeggiate/>"), chord: true))
        \(note("G", 5, 6, "quarter", notations("<arpeggiate/>"), chord: true))
        \(note("G", 4, 6, "quarter", notations("<ornaments><tremolo type=\"single\">3</tremolo></ornaments>")))
        <note><grace slash="yes"/><pitch><step>A</step><octave>4</octave></pitch><type>eighth</type></note>
        \(note("B", 4, 6, "quarter", notations("<articulations><breath-mark/></articulations>")))
        \(note("C", 5, 6, "quarter", notations("<glissando type=\"start\"/>")))
        </measure>
        <measure number="3">
        \(note("C", 6, 6, "quarter", notations("<glissando type=\"stop\"/>")))
        \(note("D", 5, 6, "quarter", notations("<technical><fingering>3</fingering></technical>")))
        <direction><direction-type><segno/></direction-type></direction>
        \(note("C", 5, 12, "half", notations("<fermata/>")))
        <barline location="right"><bar-style>light-light</bar-style></barline>
        </measure>
        </part></score-partwise>
        """
        return (try? MusicXMLParser.parse(data: Data(xml.utf8))) ?? MusicScore(title: "", composer: "", parts: [])
    }
}
