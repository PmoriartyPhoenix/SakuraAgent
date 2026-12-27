import Foundation
import CoreGraphics

/// Identifies one note or rest of a score: which part, which measure, and its
/// index in that measure's `notes`. Play Along colors and Learn to Write
/// editing refer to notes this way.
nonisolated struct ScoreNoteID: Hashable, Sendable {
    let partIndex: Int
    let measureIndex: Int
    let noteIndex: Int
}

/// A music-font glyph placed on the page (all coordinates in staff spaces).
nonisolated struct PlacedGlyph: Equatable, Sendable {
    let codepoint: UInt32
    /// Left edge of the glyph's origin.
    let x: Double
    /// The glyph's baseline.
    let y: Double
    var scale: Double = 1
}

/// A straight line segment with a thickness.
nonisolated struct PlacedLine: Equatable, Sendable {
    let startX: Double
    let startY: Double
    let endX: Double
    let endY: Double
    let thickness: Double
}

/// A curve between two points that bulges `bulge` staff spaces to one side
/// (negative = up). Used for ties and slurs.
nonisolated struct PlacedArc: Equatable, Sendable {
    let startX: Double
    let startY: Double
    let endX: Double
    let endY: Double
    let bulge: Double
    let isTie: Bool
}

/// A beam: a thick slanted bar joining stems.
nonisolated struct PlacedBeam: Equatable, Sendable {
    let startX: Double
    let startY: Double
    let endX: Double
    let endY: Double
    let thickness: Double
}

/// A short piece of text (measure numbers, ending numbers).
nonisolated struct PlacedText: Equatable, Sendable {
    let text: String
    let x: Double
    let y: Double
    /// Font size in staff spaces.
    let size: Double
    var style = Style.regular

    enum Style: Sendable {
        case regular
        /// Expression and tempo words ("dolce", "rit.").
        case italic
        /// Rehearsal marks and tempo names.
        case bold
    }
}

/// One note or rest as drawn: the notehead(s) and everything attached to it.
nonisolated struct PlacedNote: Equatable, Sendable {
    let id: ScoreNoteID
    /// Glyph of the notehead or rest.
    let glyph: PlacedGlyph
    /// Center of the notehead (or rest), for hit-testing and colors.
    let centerX: Double
    let centerY: Double
    let accidental: PlacedGlyph?
    let dots: [PlacedGlyph]
    let ledgerLines: [PlacedLine]
    let isRest: Bool
    let isGraceNote: Bool
    /// A box around the whole thing, for hit-testing.
    let bounds: CGRect
    /// For example "C♯4, quarter note, measure 3".
    let accessibilityDescription: String
}

/// One system: a line of music across the page.
nonisolated struct SystemLayout: Equatable, Sendable {
    /// Top of the system's first staff, in staff spaces from the top of the page.
    let topY: Double
    let bottomY: Double
    let leftX: Double
    let rightX: Double
    let firstMeasureIndex: Int
    let lastMeasureIndex: Int
}

/// Where a point in time falls on the page, so a cursor can follow playback.
nonisolated struct ColumnPosition: Equatable, Sendable {
    let measureIndex: Int
    /// Offset from the start of the measure, in quarter notes.
    let quarterOffset: Double
    let x: Double
    let systemIndex: Int
}

/// One staff of one measure as drawn, so a place on the page can be turned into a measure, a staff and a pitch.
nonisolated struct StaffArea: Equatable, Sendable {
    let measureIndex: Int
    let partIndex: Int
    let staffNumber: Int
    /// The staff's top line.
    let topY: Double
    /// Where notes can go, left to right.
    let leftX: Double
    let rightX: Double
}

/// A spot on a staff chosen by pointing: which measure and staff, how high, and how far along.
nonisolated struct PlacementTarget: Equatable, Sendable {
    let measureIndex: Int
    let partIndex: Int
    let staffNumber: Int
    /// Staff spaces below the staff's top line (negative above it).
    let yFromTopLine: Double
    /// 0 at the left of the writing area of the measure, 1 at the right.
    let fractionAcrossMeasure: Double
}

/// Everything to draw, with coordinates in staff spaces from the page's top-left.
nonisolated struct ScoreLayout: Equatable, Sendable {
    var width = 0.0
    var height = 0.0
    var systems: [SystemLayout] = []
    var staffLines: [PlacedLine] = []
    var barlines: [PlacedLine] = []
    var stems: [PlacedLine] = []
    var glyphs: [PlacedGlyph] = []
    var notes: [PlacedNote] = []
    var beams: [PlacedBeam] = []
    var arcs: [PlacedArc] = []
    var texts: [PlacedText] = []
    /// Brackets above endings ("1.", "2."), as lines.
    var endingBrackets: [PlacedLine] = []
    /// Tuplet brackets, hairpins, octave brackets: thin lines for markings.
    var markingLines: [PlacedLine] = []
    /// Small filled circles (the dots of repeat signs), as centers.
    var repeatDots: [CGPoint] = []
    var columns: [ColumnPosition] = []
    var staffAreas: [StaffArea] = []
    /// Rectangles of braces to draw (grand staves), as (x, top, bottom).
    var braces: [(x: Double, top: Double, bottom: Double)] = []

    static let empty = ScoreLayout()

    /// Room left of the staves for braces, in staff spaces. Drawn content starts this far in.
    static let leftMargin = 2.2

    /// The note drawn at `point` (staff-space coordinates), if any.
    func noteID(at point: CGPoint) -> ScoreNoteID? {
        notes.first { $0.bounds.contains(point) }?.id
    }

    /// The staff a point is on or near (within a few ledger lines), or nil if it is nowhere near one.
    func placementTarget(at point: CGPoint, ledgerReach: Double = 6) -> PlacementTarget? {
        let candidates = staffAreas.filter { point.x >= $0.leftX && point.x <= $0.rightX && point.y >= $0.topY - ledgerReach && point.y <= $0.topY + 4 + ledgerReach }
        guard let area = candidates.min(by: { abs($0.topY + 2 - point.y) < abs($1.topY + 2 - point.y) }) else { return nil }
        let width = max(area.rightX - area.leftX, 0.001)
        return PlacementTarget(
            measureIndex: area.measureIndex, partIndex: area.partIndex, staffNumber: area.staffNumber,
            yFromTopLine: point.y - area.topY, fractionAcrossMeasure: (point.x - area.leftX) / width
        )
    }

    /// Where `quarterOffset` quarter notes into `measureIndex` is on the page.
    func position(ofMeasure measureIndex: Int, quarterOffset: Double) -> ColumnPosition? {
        let inMeasure = columns.filter { $0.measureIndex == measureIndex }
        // The last column at or before the requested time.
        return inMeasure.last { $0.quarterOffset <= quarterOffset + 0.0001 } ?? inMeasure.first
    }

    static func == (lhs: ScoreLayout, rhs: ScoreLayout) -> Bool {
        lhs.width == rhs.width && lhs.height == rhs.height && lhs.systems == rhs.systems
            && lhs.staffLines == rhs.staffLines && lhs.barlines == rhs.barlines && lhs.stems == rhs.stems
            && lhs.glyphs == rhs.glyphs && lhs.notes == rhs.notes && lhs.beams == rhs.beams
            && lhs.arcs == rhs.arcs && lhs.texts == rhs.texts && lhs.endingBrackets == rhs.endingBrackets
            && lhs.markingLines == rhs.markingLines
            && lhs.repeatDots == rhs.repeatDots
            && lhs.columns == rhs.columns
            && lhs.braces.count == rhs.braces.count
    }
}

/// Knobs for `ScoreLayoutEngine`.
nonisolated struct ScoreLayoutOptions: Sendable {
    /// Width available for one system, in staff spaces.
    var availableWidth = 70.0
    /// A system is stretched to fill the width, but never by more than this factor.
    var maximumStretch = 1.6
    /// Show measure numbers at the start of each system.
    var showsMeasureNumbers = true
}
