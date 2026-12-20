import Foundation
import CoreGraphics

/// The start or end of a mark that stretches across notes (a hairpin or an
/// octave bracket). They are matched up after every system is placed, so a
/// mark that runs over a line break can be drawn in two pieces.
nonisolated struct SpanEvent {
    enum Kind {
        case wedgeStart(isCrescendo: Bool)
        case wedgeStop
        case octaveStart(label: String, isBelow: Bool)
        case octaveStop
    }

    let kind: Kind
    let partIndex: Int
    let staffNumber: Int
    let systemIndex: Int
    let x: Double
    let rowTop: Double
}

/// Ornaments, tuplet numbers and brackets, dynamics, pedal, hairpins and octave brackets.
nonisolated extension ScoreLayoutBuilder {
    private var markingThickness: Double { 0.12 }

    // MARK: Ornaments and fermatas

    /// Draws trills, mordents, turns and fermatas above their notes.
    mutating func placeOrnaments(units: [NotationUnit], measure: MusicMeasure, rowTop: Double) {
        for unit in units where !unit.isRest && !unit.isGrace {
            var ornaments: [MusicOrnament] = []
            for noteIndex in unit.noteIndices {
                for ornament in measure.notes[noteIndex].ornaments where !ornaments.contains(ornament) {
                    ornaments.append(ornament)
                }
            }
            guard !ornaments.isEmpty else { continue }
            // Above the highest part of the chord (its stem, when the stem points up) and the staff.
            let top = unit.needsStem && unit.stemUp ? unit.tipY : (unit.ys.min() ?? 0)
            var baseline = min(top, 0) - 0.9
            for ornament in ornaments {
                let codepoint: UInt32
                let width: Double
                switch ornament {
                case .trill: (codepoint, width) = (SMuFL.ornamentTrill, 2.4)
                case .invertedMordent: (codepoint, width) = (SMuFL.ornamentShortTrill, 1.6)
                case .mordent: (codepoint, width) = (SMuFL.ornamentMordent, 1.6)
                case .turn: (codepoint, width) = (SMuFL.ornamentTurn, 1.8)
                case .fermata: (codepoint, width) = (SMuFL.fermataAbove, 2.4)
                }
                let centerX = unit.headX + unit.headWidth / 2
                layout.glyphs.append(PlacedGlyph(codepoint: codepoint, x: centerX - width / 2, y: rowTop + baseline))
                baseline -= 1.5
            }
        }
    }

    // MARK: Tuplets

    /// Draws the number (and a bracket, when the notes are not beamed together) of each tuplet.
    mutating func placeTupletMarks(units: [NotationUnit], measure: MusicMeasure, rowTop: Double) {
        let voices = Array(Set(units.map(\.voice))).sorted()
        for (voiceRank, voice) in voices.enumerated() {
            var groups: [[Int]] = []
            var current: [Int] = []
            var currentRatio: MusicTupletRatio?
            func close() {
                if current.count >= 2 { groups.append(current) }
                current = []
                currentRatio = nil
            }
            for index in units.indices where units[index].voice == voice && !units[index].isGrace {
                guard let ratio = units[index].noteIndices.first.flatMap({ measure.notes[$0].tuplet }) else {
                    close()
                    continue
                }
                if ratio != currentRatio || current.count >= ratio.actualNotes { close() }
                currentRatio = ratio
                current.append(index)
            }
            close()

            for group in groups {
                guard let ratio = units[group[0]].noteIndices.first.flatMap({ measure.notes[$0].tuplet }) else { continue }
                drawTuplet(
                    group: group, ratio: ratio, units: units, rowTop: rowTop,
                    prefersAbove: voices.count > 1 ? voiceRank % 2 == 0 : nil
                )
            }
        }
    }

    private mutating func drawTuplet(group: [Int], ratio: MusicTupletRatio, units: [NotationUnit], rowTop: Double, prefersAbove: Bool?) {
        let members = group.map { units[$0] }
        let stemmed = members.filter { $0.needsStem }
        let above = prefersAbove ?? (stemmed.isEmpty || stemmed.filter(\.stemUp).count * 2 >= stemmed.count)
        let isBeamed = beamGroups.contains { beam in group.allSatisfy { beam.unitIndices.contains($0) } }

        // The side the bracket sits on: beyond every stem tip and notehead.
        var extreme = above ? 0.0 : 4.0
        for unit in members where !unit.isRest {
            if above {
                extreme = min(extreme, unit.needsStem && unit.stemUp ? unit.tipY : (unit.ys.min() ?? 0))
            } else {
                extreme = max(extreme, unit.needsStem && !unit.stemUp ? unit.tipY : (unit.ys.max() ?? 4))
            }
        }
        let lineY = rowTop + (above ? extreme - 1.0 : extreme + 1.0)
        let startX = members.first?.headX ?? 0
        let endX = (members.last?.headX ?? 0) + (members.last?.headWidth ?? 0)
        let centerX = (startX + endX) / 2

        let digits = String(ratio.actualNotes).compactMap { $0.wholeNumberValue }
        let digitWidth = 1.0
        var digitX = centerX - digitWidth * Double(digits.count) / 2
        for digit in digits {
            layout.glyphs.append(PlacedGlyph(codepoint: SMuFL.tupletZero + UInt32(digit), x: digitX, y: lineY + 0.55, scale: 0.9))
            digitX += digitWidth
        }
        guard !isBeamed else { return }

        // A bracket with a gap for the number and a short hook at each end toward the notes.
        let gap = digitWidth * Double(digits.count) / 2 + 0.4
        let hook = above ? 0.7 : -0.7
        func line(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) {
            layout.markingLines.append(PlacedLine(startX: x1, startY: y1, endX: x2, endY: y2, thickness: markingThickness))
        }
        line(startX, lineY, centerX - gap, lineY)
        line(centerX + gap, lineY, endX, lineY)
        line(startX, lineY, startX, lineY + hook)
        line(endX, lineY, endX, lineY + hook)
    }

    // MARK: Dynamics, pedal, hairpins and octave brackets

    /// Places the marks between notes for one staff in one measure.
    mutating func placeDirections(
        row: StaffRow, measureIndex: Int, plan: MeasurePlan, columnStarts: [Int: Double],
        contentLeft: Double, contentWidth: Double, rowTop: Double, systemIndex: Int
    ) {
        guard let measure = score.parts[row.partIndex].measures[safe: measureIndex] else { return }
        let directions = measure.directions
            .filter { $0.staffNumber == row.staffNumber }
            .sorted { $0.startDivision < $1.startDivision }
        for direction in directions {
            let x = directionX(
                division: direction.startDivision, measure: measure, plan: plan,
                columnStarts: columnStarts, contentLeft: contentLeft, contentWidth: contentWidth
            )
            // Markings below the staff sit this far under its bottom line.
            let belowBaseline = rowTop + 4 + 3.4
            switch direction.kind {
            case .dynamic(let name):
                if let codepoint = SMuFL.dynamicCodepoints[name] {
                    layout.glyphs.append(PlacedGlyph(codepoint: codepoint, x: x - 0.3, y: belowBaseline))
                } else {
                    layout.texts.append(PlacedText(text: name, x: x - 0.3, y: belowBaseline, size: 1.8))
                }
            case .pedalStart, .pedalChange:
                layout.glyphs.append(PlacedGlyph(codepoint: SMuFL.pedalMark, x: x - 0.3, y: belowBaseline))
            case .pedalStop:
                // The release star is about 1.5 wide: keep it inside the measure when it falls at the end.
                let starX = min(x - 0.3, contentLeft + contentWidth - 1.9)
                layout.glyphs.append(PlacedGlyph(codepoint: SMuFL.pedalUp, x: starX, y: belowBaseline))
            case .wedgeStart(let isCrescendo):
                record(.wedgeStart(isCrescendo: isCrescendo), row: row, systemIndex: systemIndex, x: x, rowTop: rowTop)
            case .wedgeStop:
                // End a little early so a dynamic at the same spot (for example "ff") stays clear.
                record(.wedgeStop, row: row, systemIndex: systemIndex, x: x - 0.7, rowTop: rowTop)
            case .octaveShiftStart(let label, let offset):
                record(.octaveStart(label: label, isBelow: offset > 0), row: row, systemIndex: systemIndex, x: x, rowTop: rowTop)
            case .octaveShiftStop:
                record(.octaveStop, row: row, systemIndex: systemIndex, x: x, rowTop: rowTop)
            }
        }
    }

    private mutating func record(_ kind: SpanEvent.Kind, row: StaffRow, systemIndex: Int, x: Double, rowTop: Double) {
        spanEvents.append(SpanEvent(
            kind: kind, partIndex: row.partIndex, staffNumber: row.staffNumber,
            systemIndex: systemIndex, x: x, rowTop: rowTop
        ))
    }

    /// The x of the note column at (or just before) a time inside a measure.
    private func directionX(
        division: Int, measure: MusicMeasure, plan: MeasurePlan, columnStarts: [Int: Double],
        contentLeft: Double, contentWidth: Double
    ) -> Double {
        let quarter = Double(division) / Double(max(measure.divisionsPerQuarter, 1))
        if quarter > 0, quarter >= plan.lengthInQuarters - 0.0001 { return contentLeft + contentWidth - 0.6 }
        let key = Int((quarter * 10080).rounded())
        if let column = plan.columns.last(where: { $0.key <= key }), let start = columnStarts[column.key] {
            return start + 1.4 * Double(column.graceCount) + column.accidentalSpace
        }
        return contentLeft + 0.8
    }

    // MARK: Joining spans

    /// Matches each hairpin and octave-bracket start with its end and draws it,
    /// in two pieces when a line break falls inside.
    mutating func joinSpans() {
        struct StaffKey: Hashable { let partIndex: Int; let staffNumber: Int }
        var openWedges: [StaffKey: SpanEvent] = [:]
        var openOctaves: [StaffKey: SpanEvent] = [:]

        for event in spanEvents {
            let key = StaffKey(partIndex: event.partIndex, staffNumber: event.staffNumber)
            switch event.kind {
            case .wedgeStart:
                if let stale = openWedges[key] { drawWedge(from: stale, to: nil) }
                openWedges[key] = event
            case .wedgeStop:
                if let start = openWedges.removeValue(forKey: key) { drawWedge(from: start, to: event) }
            case .octaveStart:
                if let stale = openOctaves[key] { drawOctaveBracket(from: stale, to: nil) }
                openOctaves[key] = event
            case .octaveStop:
                if let start = openOctaves.removeValue(forKey: key) { drawOctaveBracket(from: start, to: event) }
            }
        }
        // A mark that never ends runs to the end of its line.
        for start in openWedges.values { drawWedge(from: start, to: nil) }
        for start in openOctaves.values { drawOctaveBracket(from: start, to: nil) }
    }

    /// The x ranges (with their system and row top) a span covers: one, or two across a line break.
    private func pieces(from start: SpanEvent, to end: SpanEvent?) -> [(systemIndex: Int, rowTop: Double, startX: Double, endX: Double)] {
        guard layout.systems.indices.contains(start.systemIndex) else { return [] }
        let startSystem = layout.systems[start.systemIndex]
        guard let end else {
            return [(start.systemIndex, start.rowTop, start.x, startSystem.rightX - 0.6)]
        }
        if end.systemIndex == start.systemIndex {
            return [(start.systemIndex, start.rowTop, start.x, end.x)]
        }
        guard layout.systems.indices.contains(end.systemIndex) else { return [] }
        let endSystem = layout.systems[end.systemIndex]
        return [
            (start.systemIndex, start.rowTop, start.x, startSystem.rightX - 0.6),
            (end.systemIndex, end.rowTop, endSystem.leftX + 4.5, end.x),
        ]
    }

    private mutating func drawWedge(from start: SpanEvent, to end: SpanEvent?) {
        guard case .wedgeStart(let isCrescendo) = start.kind else { return }
        let parts = pieces(from: start, to: end)
        let total = max(parts.reduce(0) { $0 + ($1.endX - $1.startX) }, 0.01)
        let fullOpening = 1.4
        var covered = 0.0
        for piece in parts {
            let length = piece.endX - piece.startX
            // How open the hairpin is at the left and right of this piece (0 = closed).
            let leftFraction = covered / total
            let rightFraction = (covered + length) / total
            let leftOpen = (isCrescendo ? leftFraction : 1 - leftFraction) * fullOpening
            let rightOpen = (isCrescendo ? rightFraction : 1 - rightFraction) * fullOpening
            let centerY = piece.rowTop + 4 + 3.0
            for side in [-1.0, 1.0] {
                layout.markingLines.append(PlacedLine(
                    startX: piece.startX, startY: centerY + side * leftOpen / 2,
                    endX: piece.endX, endY: centerY + side * rightOpen / 2, thickness: markingThickness
                ))
            }
            covered += length
        }
    }

    private mutating func drawOctaveBracket(from start: SpanEvent, to end: SpanEvent?) {
        guard case .octaveStart(let label, let isBelow) = start.kind else { return }
        let parts = pieces(from: start, to: end)
        for (index, piece) in parts.enumerated() {
            // Above the staff for 8va, below it for 8vb.
            let labelBaseline = isBelow ? piece.rowTop + 4 + 2.6 : piece.rowTop - 1.0
            let lineY = isBelow ? labelBaseline - 0.65 : labelBaseline - 0.65
            var lineStart = piece.startX
            if index == 0 {
                layout.texts.append(PlacedText(text: label, x: piece.startX - 0.4, y: labelBaseline, size: 1.3))
                lineStart += label.count > 3 ? 2.6 : 2.1
            }
            var x = lineStart
            while x < piece.endX {
                let segmentEnd = min(x + 0.7, piece.endX)
                layout.markingLines.append(PlacedLine(startX: x, startY: lineY, endX: segmentEnd, endY: lineY, thickness: markingThickness))
                x += 1.15
            }
            // A short hook at the end, pointing toward the notes.
            if end != nil, index == parts.count - 1 {
                let hook = isBelow ? -0.7 : 0.7
                layout.markingLines.append(PlacedLine(startX: piece.endX, startY: lineY, endX: piece.endX, endY: lineY + hook, thickness: markingThickness))
            }
        }
    }
}
