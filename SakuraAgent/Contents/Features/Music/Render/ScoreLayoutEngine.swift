import Foundation
import CoreGraphics

/// Lays a `MusicScore` out on a page: breaks measures into systems, spaces
/// notes by duration, and produces positioned glyphs, lines, beams and arcs
/// (in staff spaces) that `ScoreCanvasView` draws. Pure and deterministic, so
/// it is unit tested without any UI.
nonisolated enum ScoreLayoutEngine {
    static func layout(score: MusicScore, options: ScoreLayoutOptions = ScoreLayoutOptions()) -> ScoreLayout {
        var builder = ScoreLayoutBuilder(score: score, options: options)
        return builder.build()
    }

    /// Horizontal space a note column needs, from the length of the shortest
    /// thing that starts there (in quarter notes). Longer notes get more room,
    /// but not proportionally (the usual logarithmic spacing).
    static func spacing(forQuarterNotes quarters: Double) -> Double {
        2.2 + 2.6 * log2(1 + 2 * max(quarters, 0.0625))
    }
}

/// One horizontal slot in a measure where notes start.
nonisolated struct MeasureColumn {
    /// Start time in 1/10080ths of a quarter note (exact for all common tuplets).
    let key: Int
    let quarterOffset: Double
    /// Grace notes before the main notes of this column.
    var graceCount = 0
    var accidentalSpace = 0.0
    var duration = 0.25
    var width: Double {
        1.4 * Double(graceCount) + accidentalSpace + ScoreLayoutEngine.spacing(forQuarterNotes: duration)
    }
}

/// Everything about a measure needed before it is placed on a system.
nonisolated struct MeasurePlan {
    var columns: [MeasureColumn] = []
    var lengthInQuarters = 4.0
    /// Notes that need an accidental drawn, with the alteration to show.
    var displayedAccidentals: [ScoreNoteID: Int] = [:]
    var startsRepeat = false
    /// For the first measure of a merged multi-measure rest: how many measures it stands for.
    var multiRestCount: Int?
    var contentWidth: Double {
        if multiRestCount != nil { return 0.8 + 9.0 + 0.8 }
        return 0.8 + (startsRepeat ? 1.6 : 0) + columns.reduce(0) { $0 + $1.width } + 0.8
    }
}

/// A staff in the score: one staff of one part.
nonisolated struct StaffRow {
    let partIndex: Int
    let staffNumber: Int
}

/// A drawn notehead remembered so ties and slurs can be joined afterwards.
nonisolated struct PlacedHead {
    let partIndex: Int
    let staffNumber: Int
    let midiNumber: Int
    let centerX: Double
    let y: Double
    let stemPointsUp: Bool
    let tiesToNext: Bool
    let tiedFromPrevious: Bool
    let slurStartCount: Int
    let slurStopCount: Int
    let glissandoStarts: Bool
    let glissandoStops: Bool
    let wavyLineStarts: Bool
    let wavyLineStops: Bool
    let rowTop: Double
    let systemIndex: Int
}

nonisolated struct ScoreLayoutBuilder {
    let score: MusicScore
    let options: ScoreLayoutOptions
    var layout = ScoreLayout()
    var rows: [StaffRow] = []
    var plans: [MeasurePlan] = []
    var heads: [PlacedHead] = []
    /// Beamed groups of the staff and measure being engraved (see `ScoreMeasureNotation.swift`).
    var beamGroups: [BeamGroup] = []
    /// Starts and ends of hairpins and octave brackets, joined after all systems are placed.
    var spanEvents: [SpanEvent] = []
    /// Right end of the last words placed on each line of text (keyed by its y), so the next ones start after it.
    var wordsRightEdges: [Double: Double] = [:]
    /// Measures folded into an earlier multi-measure rest (not drawn on their own).
    var hiddenMeasures: Set<Int> = []
    var lastDisplayedMeasureIndex = 0

    // Vertical spacing, in staff spaces.
    private let firstSystemTop = 7.0
    private let gapBetweenStavesOfOnePart = 7.0
    private let gapBetweenParts = 8.0
    private let gapBetweenSystems = 10.0

    init(score: MusicScore, options: ScoreLayoutOptions) {
        self.score = score
        self.options = options
    }

    mutating func build() -> ScoreLayout {
        rows = score.parts.enumerated().flatMap { partIndex, part in
            (1...max(part.staffCount, 1)).map { StaffRow(partIndex: partIndex, staffNumber: $0) }
        }
        guard !rows.isEmpty, score.measureCount > 0 else { return .empty }

        plans = (0..<score.measureCount).map { planMeasure(at: $0) }
        mergeMultiMeasureRests()
        let systemMeasureLists = breakIntoSystems()

        var topY = firstSystemTop
        for (systemIndex, measureIndices) in systemMeasureLists.enumerated() {
            let isLastSystem = systemIndex == systemMeasureLists.count - 1
            let bottomY = placeSystem(
                index: systemIndex, measureIndices: measureIndices, topY: topY, isLastSystem: isLastSystem
            )
            topY = bottomY + gapBetweenSystems
        }
        layout.width = options.availableWidth
        layout.height = (layout.systems.last?.bottomY ?? 0) + 4
        joinTiesAndSlurs()
        joinSpans()
        joinGlissandi()
        joinTrillLines()
        return layout
    }

    // MARK: Planning

    /// Columns, spacing and accidentals for one measure across all staves.
    private func planMeasure(at measureIndex: Int) -> MeasurePlan {
        var columnsByKey: [Int: MeasureColumn] = [:]
        var plan = MeasurePlan()
        var contentEnd = 0.0
        var fullLength = 0.0

        for row in rows {
            let part = score.parts[row.partIndex]
            guard part.measures.indices.contains(measureIndex) else { continue }
            let measure = part.measures[measureIndex]
            let divisionsPerQuarter = Double(max(measure.divisionsPerQuarter, 1))
            fullLength = max(fullLength, Double(measure.fullMeasureDivisions) / divisionsPerQuarter)
            plan.startsRepeat = plan.startsRepeat || measure.startsRepeat

            // Accidentals in force inside this measure, starting from the key signature.
            var accidentalsInForce: [String: Int] = [:]
            let noteIndices = measure.notes.indices
                .filter { measure.notes[$0].staffNumber == row.staffNumber }
                .sorted { (measure.notes[$0].startDivision, $0) < (measure.notes[$1].startDivision, $1) }

            for noteIndex in noteIndices {
                let note = measure.notes[noteIndex]
                let quarterStart = Double(note.startDivision) / divisionsPerQuarter
                let key = Int((quarterStart * 10080).rounded())
                var column = columnsByKey[key] ?? MeasureColumn(key: key, quarterOffset: quarterStart)
                if note.isGraceNote, !note.isChordMember { column.graceCount += 1 }
                // A rolled-chord wiggle sits left of the chord, like an accidental.
                if note.isArpeggiated { column.accidentalSpace = max(column.accidentalSpace, 1.3) }
                contentEnd = max(contentEnd, quarterStart + Double(note.durationDivisions) / divisionsPerQuarter)

                if let pitch = note.pitch {
                    let letterAndOctave = "\(pitch.step.rawValue)\(pitch.octave)"
                    let inForce = accidentalsInForce[letterAndOctave]
                        ?? StaffGeometry.keySignatureAlter(for: pitch.step, fifths: measure.keyFifths)
                    if pitch.alter != inForce, !note.tiedFromPrevious {
                        plan.displayedAccidentals[ScoreNoteID(partIndex: row.partIndex, measureIndex: measureIndex, noteIndex: noteIndex)] = pitch.alter
                        column.accidentalSpace = max(column.accidentalSpace, 1.3)
                    }
                    accidentalsInForce[letterAndOctave] = pitch.alter
                }
                columnsByKey[key] = column
            }
        }

        var columns = columnsByKey.values.sorted { $0.key < $1.key }
        if columns.isEmpty { columns = [MeasureColumn(key: 0, quarterOffset: 0)] }
        // A column lasts until the next one starts (the last until the measure ends).
        let measureEnd = max(contentEnd, columns.count == 1 ? max(fullLength, 1) : 0.25)
        for index in columns.indices {
            let next = index + 1 < columns.count ? columns[index + 1].quarterOffset : measureEnd
            columns[index].duration = max(next - columns[index].quarterOffset, 0.125)
        }
        plan.columns = columns
        plan.lengthInQuarters = measureEnd
        return plan
    }

    // MARK: Multi-measure rests

    /// Folds runs of empty measures after a "multiple rest" mark into one wide measure.
    private mutating func mergeMultiMeasureRests() {
        func isEmpty(_ measureIndex: Int) -> Bool {
            score.parts.allSatisfy { part in
                guard let measure = part.measures[safe: measureIndex] else { return true }
                return !measure.notes.contains { !$0.isRest }
            }
        }
        var index = 0
        while index < plans.count {
            if let count = score.parts.first?.measures[safe: index]?.multipleRestCount, count > 1, isEmpty(index) {
                var merged = 1
                while merged < count, index + merged < plans.count, isEmpty(index + merged),
                      score.parts.first?.measures[safe: index + merged]?.multipleRestCount == nil {
                    hiddenMeasures.insert(index + merged)
                    merged += 1
                }
                if merged > 1 { plans[index].multiRestCount = merged }
                index += merged
            } else {
                index += 1
            }
        }
        lastDisplayedMeasureIndex = (0..<plans.count).last { !hiddenMeasures.contains($0) } ?? 0
    }

    // MARK: Headers (clef, key and time signature)

    struct HeaderFlags {
        var clef = false
        var key = false
        var time = false
    }

    /// Which signatures to show at the start of a measure for a staff.
    func headerFlags(row: StaffRow, measureIndex: Int, atSystemStart: Bool) -> HeaderFlags {
        let part = score.parts[row.partIndex]
        guard part.measures.indices.contains(measureIndex) else { return HeaderFlags() }
        let measure = part.measures[measureIndex]
        guard measureIndex > 0, part.measures.indices.contains(measureIndex - 1) else {
            return HeaderFlags(clef: true, key: true, time: true)
        }
        let previous = part.measures[measureIndex - 1]
        let clefChanged = measure.clefsByStaff[row.staffNumber] != previous.clefsByStaff[row.staffNumber]
        let keyChanged = measure.keyFifths != previous.keyFifths
        let timeChanged = measure.beatsPerMeasure != previous.beatsPerMeasure || measure.beatUnit != previous.beatUnit
        return HeaderFlags(
            clef: atSystemStart || clefChanged,
            key: atSystemStart || keyChanged,
            time: timeChanged
        )
    }

    func headerWidth(measureIndex: Int, atSystemStart: Bool) -> Double {
        var widest = 0.0
        for row in rows {
            let flags = headerFlags(row: row, measureIndex: measureIndex, atSystemStart: atSystemStart)
            guard score.parts[row.partIndex].measures.indices.contains(measureIndex) else { continue }
            let fifths = score.parts[row.partIndex].measures[measureIndex].keyFifths
            var width = 0.0
            if flags.clef { width += 3.3 }
            if flags.key, fifths != 0 { width += Double(min(abs(fifths), 7)) * 1.15 + 0.9 }
            if flags.time { width += 3.1 }
            widest = max(widest, width)
        }
        return widest + (atSystemStart ? 0.8 : 0) + (widest > 0 ? 0.4 : 0)
    }

    // MARK: Breaking into systems

    /// Measure indices for each system, filling the available width greedily.
    private func breakIntoSystems() -> [[Int]] {
        var systems: [[Int]] = []
        var current: [Int] = []
        var used = 0.0
        for measureIndex in plans.indices where !hiddenMeasures.contains(measureIndex) {
            let widthIfFirst = headerWidth(measureIndex: measureIndex, atSystemStart: true) + plans[measureIndex].contentWidth
            let widthIfLater = headerWidth(measureIndex: measureIndex, atSystemStart: false) + plans[measureIndex].contentWidth
            let width = current.isEmpty ? widthIfFirst : widthIfLater
            if !current.isEmpty, used + width > options.availableWidth {
                systems.append(current)
                current = [measureIndex]
                used = widthIfFirst
            } else {
                current.append(measureIndex)
                used += width
            }
        }
        if !current.isEmpty { systems.append(current) }
        return systems
    }

    // MARK: Placing one system

    /// Places every measure of a system; returns the y of the system's bottom staff line.
    private mutating func placeSystem(index systemIndex: Int, measureIndices: [Int], topY: Double, isLastSystem: Bool) -> Double {
        // Vertical position of each staff row.
        var rowTops: [Double] = []
        var nextTop = topY
        for (rowIndex, row) in rows.enumerated() {
            rowTops.append(nextTop)
            let followingRow = rowIndex + 1 < rows.count ? rows[rowIndex + 1] : nil
            let gap = followingRow?.partIndex == row.partIndex ? gapBetweenStavesOfOnePart : gapBetweenParts
            nextTop += 4 + gap
        }
        let bottomY = (rowTops.last ?? topY) + 4

        // Natural width of the system, then how much its columns may stretch.
        var headerTotal = 0.0
        var contentTotal = 0.0
        for (position, measureIndex) in measureIndices.enumerated() {
            headerTotal += headerWidth(measureIndex: measureIndex, atSystemStart: position == 0)
            contentTotal += plans[measureIndex].contentWidth
        }
        let wantedContent = options.availableWidth - headerTotal
        let stretch = isLastSystem && wantedContent > contentTotal * 1.0
            ? 1.0
            : min(options.maximumStretch, max(wantedContent / max(contentTotal, 0.01), 0.5))

        var cursorX = 0.0
        let systemLeft = 0.0
        for (position, measureIndex) in measureIndices.enumerated() {
            let atStart = position == 0
            let header = headerWidth(measureIndex: measureIndex, atSystemStart: atStart)
            let plan = plans[measureIndex]
            let measureWidth = header + plan.contentWidth * stretch
            let measureLeft = cursorX
            let contentLeft = measureLeft + header

            placeHeader(measureIndex: measureIndex, atSystemStart: atStart, left: measureLeft, rowTops: rowTops)
            let columnStarts = placeColumns(
                measureIndex: measureIndex, plan: plan, contentLeft: contentLeft, stretch: stretch, systemIndex: systemIndex
            )
            for rowIndex in rows.indices {
                layout.staffAreas.append(StaffArea(
                    measureIndex: measureIndex, partIndex: rows[rowIndex].partIndex, staffNumber: rows[rowIndex].staffNumber,
                    topY: rowTops[rowIndex], leftX: contentLeft, rightX: measureLeft + measureWidth
                ))
                placeNotation(
                    row: rows[rowIndex], measureIndex: measureIndex, plan: plan, columnStarts: columnStarts,
                    contentLeft: contentLeft, contentWidth: plan.contentWidth * stretch,
                    rowTop: rowTops[rowIndex], systemIndex: systemIndex
                )
                placeDirections(
                    row: rows[rowIndex], measureIndex: measureIndex, plan: plan, columnStarts: columnStarts,
                    contentLeft: contentLeft, contentWidth: plan.contentWidth * stretch,
                    rowTop: rowTops[rowIndex], systemIndex: systemIndex
                )
            }
            placeBarlinesAndMarks(
                measureIndex: measureIndex, measureLeft: measureLeft, contentLeft: contentLeft,
                measureRight: measureLeft + measureWidth, rowTops: rowTops, atSystemStart: atStart,
                isLastMeasureOfScore: measureIndex == lastDisplayedMeasureIndex
            )
            cursorX += measureWidth
        }

        let systemRight = cursorX
        // Staff lines run the whole system.
        for rowTop in rowTops {
            for lineNumber in 0..<5 {
                let y = rowTop + Double(lineNumber)
                layout.staffLines.append(PlacedLine(startX: systemLeft, startY: y, endX: systemRight, endY: y, thickness: SMuFL.staffLineThickness))
            }
        }
        placeSystemStart(rowTops: rowTops, left: systemLeft)
        layout.systems.append(SystemLayout(
            topY: topY, bottomY: bottomY, leftX: systemLeft, rightX: systemRight,
            firstMeasureIndex: measureIndices.first ?? 0, lastMeasureIndex: measureIndices.last ?? 0
        ))
        return bottomY
    }

    /// Clef, key and time signature at the start of a measure.
    private mutating func placeHeader(measureIndex: Int, atSystemStart: Bool, left: Double, rowTops: [Double]) {
        for (rowIndex, row) in rows.enumerated() {
            let part = score.parts[row.partIndex]
            guard part.measures.indices.contains(measureIndex) else { continue }
            let measure = part.measures[measureIndex]
            let flags = headerFlags(row: row, measureIndex: measureIndex, atSystemStart: atSystemStart)
            let clef = measure.clefsByStaff[row.staffNumber] ?? .treble
            var x = left + (atSystemStart ? 0.8 : 0)
            let top = rowTops[rowIndex]

            if flags.clef {
                let codepoint: UInt32
                switch clef.sign {
                case "F": codepoint = SMuFL.fClef
                case "C": codepoint = SMuFL.cClef
                default: codepoint = SMuFL.gClef
                }
                let scale = atSystemStart ? 1.0 : 0.8
                layout.glyphs.append(PlacedGlyph(codepoint: codepoint, x: x, y: top + Double(5 - clef.line), scale: scale))
                x += 3.3
            }
            if flags.key, measure.keyFifths != 0 {
                for accidental in StaffGeometry.keySignatureAccidentals(fifths: measure.keyFifths, clef: clef) {
                    let codepoint = accidental.isSharp ? SMuFL.accidentalSharp : SMuFL.accidentalFlat
                    layout.glyphs.append(PlacedGlyph(codepoint: codepoint, x: x, y: top + accidental.y))
                    x += 1.15
                }
                x += 0.9
            }
            if flags.time {
                switch measure.timeSymbol {
                case .common:
                    layout.glyphs.append(centeredGlyph(SMuFL.timeSigCommon, centerX: x + 1.3, centerY: top + 2))
                case .cut:
                    layout.glyphs.append(centeredGlyph(SMuFL.timeSigCutCommon, centerX: x + 1.3, centerY: top + 2))
                case .numbers:
                    placeTimeSignature(beats: measure.beatsPerMeasure, unit: measure.beatUnit, x: x, top: top)
                }
            }
        }
    }

    private mutating func placeTimeSignature(beats: Int, unit: Int, x: Double, top: Double) {
        let digitWidth = 1.8
        func placeNumber(_ number: Int, baseline: Double) {
            let digits = String(number).compactMap { $0.wholeNumberValue }
            let totalWidth = digitWidth * Double(digits.count)
            // Center the number inside the 2.6-wide time-signature area.
            var digitX = x + (2.6 - totalWidth) / 2
            for digit in digits {
                layout.glyphs.append(PlacedGlyph(codepoint: SMuFL.timeSigZero + UInt32(digit), x: digitX, y: top + baseline))
                digitX += digitWidth
            }
        }
        placeNumber(beats, baseline: 2)
        placeNumber(unit, baseline: 4)
    }

    /// Records column x positions (for notation and the playback cursor).
    private mutating func placeColumns(measureIndex: Int, plan: MeasurePlan, contentLeft: Double, stretch: Double, systemIndex: Int) -> [Int: Double] {
        var starts: [Int: Double] = [:]
        var x = contentLeft + (0.8 + (plan.startsRepeat ? 1.6 : 0)) * stretch
        for column in plan.columns {
            starts[column.key] = x
            let headX = x + 1.4 * Double(column.graceCount) + column.accidentalSpace
            layout.columns.append(ColumnPosition(
                measureIndex: measureIndex, quarterOffset: column.quarterOffset, x: headX, systemIndex: systemIndex
            ))
            x += column.width * stretch
        }
        return starts
    }

    // MARK: Barlines, braces, repeats, endings

    private mutating func placeBarlinesAndMarks(
        measureIndex: Int, measureLeft: Double, contentLeft: Double, measureRight: Double,
        rowTops: [Double], atSystemStart: Bool, isLastMeasureOfScore: Bool
    ) {
        for part in score.parts.indices {
            let partRows = rows.indices.filter { rows[$0].partIndex == part }
            guard let firstRow = partRows.first, let lastRow = partRows.last,
                  score.parts[part].measures.indices.contains(measureIndex) else { continue }
            let measure = score.parts[part].measures[measureIndex]
            let top = rowTops[firstRow]
            let bottom = rowTops[lastRow] + 4

            func vertical(_ x: Double, thickness: Double) {
                layout.barlines.append(PlacedLine(startX: x, startY: top, endX: x, endY: bottom, thickness: thickness))
            }
            func dots(atX x: Double) {
                for rowIndex in partRows {
                    layout.repeatDots.append(CGPoint(x: x, y: rowTops[rowIndex] + 1.5))
                    layout.repeatDots.append(CGPoint(x: x, y: rowTops[rowIndex] + 2.5))
                }
            }

            // End of measure.
            if measure.endsRepeat {
                vertical(measureRight - 0.9, thickness: SMuFL.barlineThickness)
                vertical(measureRight - 0.35, thickness: SMuFL.thickBarlineThickness)
                dots(atX: measureRight - 1.55)
            } else if isLastMeasureOfScore {
                vertical(measureRight - 0.75, thickness: SMuFL.barlineThickness)
                vertical(measureRight - 0.25, thickness: SMuFL.thickBarlineThickness)
            } else if measure.endBarStyle == .double {
                vertical(measureRight - 0.4, thickness: SMuFL.barlineThickness)
                vertical(measureRight, thickness: SMuFL.barlineThickness)
            } else if measure.endBarStyle == .final {
                vertical(measureRight - 0.75, thickness: SMuFL.barlineThickness)
                vertical(measureRight - 0.25, thickness: SMuFL.thickBarlineThickness)
            } else {
                vertical(measureRight, thickness: SMuFL.barlineThickness)
            }
            // Start of a repeated section.
            if measure.startsRepeat {
                vertical(contentLeft + 0.25, thickness: SMuFL.thickBarlineThickness)
                vertical(contentLeft + 0.8, thickness: SMuFL.barlineThickness)
                dots(atX: contentLeft + 1.5)
            }
        }

        // Measure number above the first staff of each system, ending brackets above the system.
        let firstTop = rowTops.first ?? 0
        if options.showsMeasureNumbers, atSystemStart, let number = score.parts.first?.measures[safe: measureIndex]?.number {
            layout.texts.append(PlacedText(text: number, x: measureLeft + 0.8, y: firstTop - 3.6, size: 1.5))
        }
        if let endings = score.parts.first?.measures[safe: measureIndex]?.endingNumbers, !endings.isEmpty {
            let previousEndings = measureIndex > 0 ? score.parts.first?.measures[safe: measureIndex - 1]?.endingNumbers : nil
            let bracketY = firstTop - 2.4
            if previousEndings != endings || atSystemStart {
                // Start of this ending: a hook down and its number.
                layout.endingBrackets.append(PlacedLine(startX: contentLeft + 0.2, startY: bracketY, endX: contentLeft + 0.2, endY: bracketY + 1.2, thickness: 0.12))
                let label = endings.map(String.init).joined(separator: ",") + "."
                layout.texts.append(PlacedText(text: label, x: contentLeft + 0.5, y: bracketY + 1.3, size: 1.3))
            }
            layout.endingBrackets.append(PlacedLine(startX: contentLeft + 0.2, startY: bracketY, endX: measureRight - 0.2, endY: bracketY, thickness: 0.12))
        }
    }

    /// Left barline joining a part's staves (and all parts), plus braces for grand staves.
    private mutating func placeSystemStart(rowTops: [Double], left: Double) {
        if let first = rowTops.first, let last = rowTops.last, score.parts.count > 1 {
            layout.barlines.append(PlacedLine(startX: left, startY: first, endX: left, endY: last + 4, thickness: SMuFL.barlineThickness))
        }
        for part in score.parts.indices {
            let partRows = rows.indices.filter { rows[$0].partIndex == part }
            guard let firstRow = partRows.first, let lastRow = partRows.last else { continue }
            layout.barlines.append(PlacedLine(startX: left, startY: rowTops[firstRow], endX: left, endY: rowTops[lastRow] + 4, thickness: SMuFL.barlineThickness))
            if partRows.count > 1 {
                layout.braces.append((x: left - 1.6, top: rowTops[firstRow], bottom: rowTops[lastRow] + 4))
            }
        }
    }

    // MARK: Ties and slurs

    /// Joins tied notes of equal pitch and slur starts to slur ends.
    private mutating func joinTiesAndSlurs() {
        struct StaffKey: Hashable { let partIndex: Int; let staffNumber: Int }
        struct TieKey: Hashable { let partIndex: Int; let staffNumber: Int; let midiNumber: Int }
        var pendingTies: [TieKey: PlacedHead] = [:]
        var openSlurs: [StaffKey: [PlacedHead]] = [:]

        for head in heads {
            let tieKey = TieKey(partIndex: head.partIndex, staffNumber: head.staffNumber, midiNumber: head.midiNumber)
            if head.tiedFromPrevious, let start = pendingTies.removeValue(forKey: tieKey) {
                addArcs(from: start, to: head, isTie: true)
            }
            if head.tiesToNext { pendingTies[tieKey] = head }

            let staffKey = StaffKey(partIndex: head.partIndex, staffNumber: head.staffNumber)
            for _ in 0..<head.slurStopCount {
                if let start = openSlurs[staffKey]?.popLast() { addArcs(from: start, to: head, isTie: false) }
            }
            for _ in 0..<head.slurStartCount { openSlurs[staffKey, default: []].append(head) }
        }
    }

    /// One arc when both ends are on the same system, otherwise a half-arc on each.
    private mutating func addArcs(from start: PlacedHead, to end: PlacedHead, isTie: Bool) {
        // The curve goes on the side of the noteheads, away from the stem.
        let bulgeDirection: Double = start.stemPointsUp ? 1 : -1
        let startY = start.y + bulgeDirection * 0.6
        let endY = end.y + bulgeDirection * 0.6
        func bulge(forLength length: Double) -> Double {
            bulgeDirection * (isTie ? 0.7 : min(2.4, 0.8 + length * 0.07))
        }
        if start.systemIndex == end.systemIndex {
            let length = end.centerX - start.centerX
            layout.arcs.append(PlacedArc(
                startX: start.centerX + 0.4, startY: startY, endX: end.centerX - 0.4, endY: endY,
                bulge: bulge(forLength: length), isTie: isTie
            ))
        } else if layout.systems.indices.contains(start.systemIndex), layout.systems.indices.contains(end.systemIndex) {
            let startSystem = layout.systems[start.systemIndex]
            let endSystem = layout.systems[end.systemIndex]
            layout.arcs.append(PlacedArc(
                startX: start.centerX + 0.4, startY: startY, endX: startSystem.rightX - 0.6, endY: startY,
                bulge: bulge(forLength: 4), isTie: isTie
            ))
            layout.arcs.append(PlacedArc(
                startX: max(endSystem.leftX + 4, end.centerX - 4), startY: endY, endX: end.centerX - 0.4, endY: endY,
                bulge: bulge(forLength: 4), isTie: isTie
            ))
        }
    }
}

nonisolated extension Array {
    /// The element at `index`, or `nil` when it is out of range.
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
