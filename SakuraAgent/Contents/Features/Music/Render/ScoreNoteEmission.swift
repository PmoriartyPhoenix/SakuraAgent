import Foundation
import CoreGraphics

/// Turns engraved units into the glyphs, lines and beams the canvas draws.
nonisolated extension ScoreLayoutBuilder {
    // MARK: Pitched notes and chords

    mutating func placePitchedUnit(
        unit: NotationUnit, flippedLocalIndices: Set<Int>, measure: MusicMeasure, measureIndex: Int,
        row: StaffRow, plan: MeasurePlan, rowTop: Double, systemIndex: Int
    ) {
        let scale = unit.isGrace || unit.isCue ? 0.66 : 1.0
        let headWidth = unit.headWidth
        let hasFlippedHead = !flippedLocalIndices.isEmpty
        // Noteheads sit left of an up stem and right of a down stem; flipped ones go to the other side.
        let normalX = unit.headX + (!unit.stemUp && hasFlippedHead ? headWidth : 0)
        let flippedX = unit.stemUp ? normalX + headWidth : normalX - headWidth

        // Ledger lines, merged per line across the chord's noteheads.
        var ledgerRanges: [Double: (minX: Double, maxX: Double)] = [:]
        // Accidentals stacked in columns to the left of the chord.
        var accidentalColumnsLastY: [[Double]] = []
        let leftmostHeadX = min(normalX, hasFlippedHead ? flippedX : normalX)
        let rightmostHeadRight = max(normalX, hasFlippedHead ? flippedX : normalX) + headWidth

        let accidentalOrder = unit.noteIndices.indices.sorted { unit.ys[$0] < unit.ys[$1] }
        var accidentalForLocalIndex: [Int: PlacedGlyph] = [:]
        for local in accidentalOrder {
            let id = ScoreNoteID(partIndex: row.partIndex, measureIndex: measureIndex, noteIndex: unit.noteIndices[local])
            guard let alter = plan.displayedAccidentals[id] else { continue }
            let y = unit.ys[local]
            var column = 0
            while column < accidentalColumnsLastY.count,
                  accidentalColumnsLastY[column].contains(where: { abs($0 - y) < 2.6 }) {
                column += 1
            }
            if column == accidentalColumnsLastY.count { accidentalColumnsLastY.append([]) }
            accidentalColumnsLastY[column].append(y)
            let x = leftmostHeadX - 0.25 - 1.0 * scale - Double(column) * 1.05
            accidentalForLocalIndex[local] = PlacedGlyph(
                codepoint: Self.accidentalCodepoint(for: alter), x: x, y: rowTop + y, scale: scale
            )
        }

        for (local, noteIndex) in unit.noteIndices.enumerated() {
            let note = measure.notes[noteIndex]
            let y = unit.ys[local]
            let x = flippedLocalIndices.contains(local) ? flippedX : normalX
            for ledgerY in StaffGeometry.ledgerLineYs(forNoteY: y) {
                let range = (minX: x - SMuFL.ledgerLineExtension * scale, maxX: x + headWidth + SMuFL.ledgerLineExtension * scale)
                if let existing = ledgerRanges[ledgerY] {
                    ledgerRanges[ledgerY] = (min(existing.minX, range.minX), max(existing.maxX, range.maxX))
                } else {
                    ledgerRanges[ledgerY] = range
                }
            }

            let headCodepoint: UInt32
            switch unit.type {
            case .whole, .breve, .long: headCodepoint = SMuFL.noteheadWhole
            case .half: headCodepoint = SMuFL.noteheadHalf
            default: headCodepoint = SMuFL.noteheadBlack
            }
            // A muted or percussive note is drawn as an "x" whatever its length.
            let shownHeadCodepoint = note.notehead == .x ? SMuFL.noteheadXBlack : headCodepoint
            let dotYOffset = abs(y - y.rounded()) < 0.01 ? -0.5 : 0.0
            let dots = (0..<unit.dotCount).map { dotNumber in
                PlacedGlyph(
                    codepoint: SMuFL.augmentationDot,
                    x: rightmostHeadRight + 0.35 + 0.6 * Double(dotNumber),
                    y: rowTop + y + dotYOffset, scale: scale
                )
            }
            let midiNumber = note.pitch?.midiNumber ?? 0
            let id = ScoreNoteID(partIndex: row.partIndex, measureIndex: measureIndex, noteIndex: noteIndex)
            let ledgerLines: [PlacedLine] = local == 0
                ? ledgerRanges.map { ledgerY, range in
                    PlacedLine(startX: range.minX, startY: rowTop + ledgerY, endX: range.maxX, endY: rowTop + ledgerY, thickness: SMuFL.ledgerLineThickness)
                }
                : []
            let accidental = accidentalForLocalIndex[local]
            let boundsLeft = (accidental?.x ?? x) - 0.1
            layout.notes.append(PlacedNote(
                id: id,
                glyph: PlacedGlyph(codepoint: shownHeadCodepoint, x: x, y: rowTop + y, scale: scale),
                centerX: x + headWidth / 2, centerY: rowTop + y,
                accidental: accidental, dots: dots, ledgerLines: ledgerLines,
                isRest: false, isGraceNote: unit.isGrace,
                bounds: CGRect(x: boundsLeft, y: rowTop + y - 0.7, width: x + headWidth + 0.1 - boundsLeft, height: 1.4),
                accessibilityDescription: Self.describe(note: note, type: unit.type, measureNumber: measure.number)
            ))
            heads.append(PlacedHead(
                partIndex: row.partIndex, staffNumber: row.staffNumber, midiNumber: midiNumber,
                centerX: x + headWidth / 2, y: rowTop + y, stemPointsUp: unit.stemUp,
                tiesToNext: note.tiesToNext, tiedFromPrevious: note.tiedFromPrevious,
                slurStartCount: note.slurStartCount, slurStopCount: note.slurStopCount,
                glissandoStarts: note.glissandoStarts, glissandoStops: note.glissandoStops,
                wavyLineStarts: note.wavyLineStarts, wavyLineStops: note.wavyLineStops, rowTop: rowTop, systemIndex: systemIndex
            ))
        }
    }

    static func accidentalCodepoint(for alter: Int) -> UInt32 {
        switch alter {
        case ...(-2): return SMuFL.accidentalDoubleFlat
        case -1: return SMuFL.accidentalFlat
        case 1: return SMuFL.accidentalSharp
        case 2...: return SMuFL.accidentalDoubleSharp
        default: return SMuFL.accidentalNatural
        }
    }

    // MARK: Rests

    mutating func placeRest(
        unit: NotationUnit, measure: MusicMeasure, measureIndex: Int, row: StaffRow,
        contentLeft: Double, contentWidth: Double, unitCount: Int, rowTop: Double,
        isMultiVoice: Bool, voiceRank: Int
    ) {
        guard let noteIndex = unit.noteIndices.first else { return }
        let note = measure.notes[noteIndex]
        let fillsMeasure = measure.fullMeasureDivisions > 0 && note.durationDivisions >= measure.fullMeasureDivisions
        let type: MusicNoteType = fillsMeasure ? .whole : unit.type
        // Rests sit on fixed lines; with several voices they move apart.
        let voiceShift = isMultiVoice ? (voiceRank % 2 == 0 ? -1.5 : 1.5) : 0
        let baseline: Double
        let codepoint: UInt32
        switch type {
        case .whole, .breve, .long: (codepoint, baseline) = (SMuFL.restWhole, 1.0)
        case .half: (codepoint, baseline) = (SMuFL.restHalf, 2.0)
        case .quarter: (codepoint, baseline) = (SMuFL.restQuarter, 2.0)
        case .eighth: (codepoint, baseline) = (SMuFL.rest8th, 2.0)
        case .sixteenth: (codepoint, baseline) = (SMuFL.rest16th, 2.0)
        case .thirtySecond: (codepoint, baseline) = (SMuFL.rest32nd, 3.0)
        case .sixtyFourth: (codepoint, baseline) = (SMuFL.rest64th, 3.0)
        }
        let restWidth = 1.2
        let x = fillsMeasure ? contentLeft + contentWidth / 2 - restWidth / 2 : unit.headX
        let y = rowTop + baseline + voiceShift
        // A rest that fills the measure is a whole-measure rest, whatever its length, so it takes no dots.
        let dots = (0..<(fillsMeasure ? 0 : unit.dotCount)).map { PlacedGlyph(codepoint: SMuFL.augmentationDot, x: x + restWidth + 0.3 + 0.6 * Double($0), y: y - 0.5) }
        let id = ScoreNoteID(partIndex: row.partIndex, measureIndex: measureIndex, noteIndex: noteIndex)
        layout.notes.append(PlacedNote(
            id: id, glyph: PlacedGlyph(codepoint: codepoint, x: x, y: y),
            centerX: x + restWidth / 2, centerY: y, accidental: nil, dots: dots, ledgerLines: [],
            isRest: true, isGraceNote: false,
            bounds: CGRect(x: x - 0.1, y: y - 1.2, width: restWidth + 0.2, height: 2.4),
            accessibilityDescription: Self.describe(note: note, type: type, measureNumber: measure.number)
        ))
    }

    // MARK: Stems, flags and beams

    /// Draws every stem, the flags of unbeamed notes, and the beams of each group.
    mutating func placeStemsFlagsAndBeams(units: [NotationUnit], rowTop: Double) {
        let beamedUnitIndices = Set(beamGroups.flatMap(\.unitIndices))
        for (index, unit) in units.enumerated() where unit.needsStem {
            layout.stems.append(PlacedLine(
                startX: unit.stemX, startY: rowTop + unit.stemStartY, endX: unit.stemX, endY: rowTop + unit.tipY,
                thickness: SMuFL.stemThickness
            ))
            guard unit.beamLevel > 0, !beamedUnitIndices.contains(index) else { continue }
            // A flag hangs from the stem tip: the first flag glyph is the eighth, 2 code points per level.
            let flagCodepoint = SMuFL.flag8thUp + UInt32((unit.beamLevel - 1) * 2) + (unit.stemUp ? 0 : 1)
            layout.glyphs.append(PlacedGlyph(
                codepoint: flagCodepoint, x: unit.stemX - SMuFL.stemThickness / 2, y: rowTop + unit.tipY,
                scale: unit.isGrace ? 0.66 : 1
            ))
        }

        for group in beamGroups {
            guard let firstIndex = group.unitIndices.first, let lastIndex = group.unitIndices.last else { continue }
            let first = units[firstIndex]
            let last = units[lastIndex]
            let towardNotes: Double = first.stemUp ? 1 : -1
            let slope = (last.tipY - first.tipY) / max(last.stemX - first.stemX, 0.01)
            let maximumLevel = group.unitIndices.map { units[$0].beamLevel }.max() ?? 1

            func beamY(at x: Double, level: Int) -> Double {
                // The first beam's outer edge is at the stem tip; later beams stack toward the notes.
                let outerEdge = first.tipY + slope * (x - first.stemX)
                return outerEdge + towardNotes * (SMuFL.beamThickness / 2 + Double(level - 1) * (SMuFL.beamThickness + SMuFL.beamSpacing))
            }
            let halfStem = SMuFL.stemThickness / 2
            for level in 1...maximumLevel {
                // Consecutive units that carry this level of beam.
                var runStart: Int?
                func closeRun(endingBefore position: Int) {
                    guard let start = runStart else { return }
                    let indicesInRun = Array(group.unitIndices[start..<position])
                    runStart = nil
                    if indicesInRun.count >= 2, let runFirst = indicesInRun.first, let runLast = indicesInRun.last {
                        let startX = units[runFirst].stemX - halfStem
                        let endX = units[runLast].stemX + halfStem
                        layout.beams.append(PlacedBeam(
                            startX: startX, startY: rowTop + beamY(at: startX, level: level),
                            endX: endX, endY: rowTop + beamY(at: endX, level: level), thickness: SMuFL.beamThickness
                        ))
                    } else if let only = indicesInRun.first {
                        // A lone short note gets a stub beam pointing at its neighbour.
                        let isLastInGroup = only == group.unitIndices.last
                        let stubLength = 1.1
                        let stemX = units[only].stemX
                        let startX = isLastInGroup ? stemX - stubLength : stemX - halfStem
                        let endX = isLastInGroup ? stemX + halfStem : stemX + stubLength
                        layout.beams.append(PlacedBeam(
                            startX: startX, startY: rowTop + beamY(at: startX, level: level),
                            endX: endX, endY: rowTop + beamY(at: endX, level: level), thickness: SMuFL.beamThickness
                        ))
                    }
                }
                for (position, unitIndex) in group.unitIndices.enumerated() {
                    if units[unitIndex].beamLevel >= level {
                        if runStart == nil { runStart = position }
                    } else {
                        closeRun(endingBefore: position)
                    }
                }
                closeRun(endingBefore: group.unitIndices.count)
            }
        }
    }

    // MARK: Accessibility text

    /// For example "C♯4, quarter note, measure 3" or "Quarter rest, measure 3".
    static func describe(note: MusicNote, type: MusicNoteType, measureNumber: String) -> String {
        let typeName = typeName(type)
        guard let pitch = note.pitch else {
            return appString("\(typeName) rest, measure \(measureNumber)")
        }
        if note.isGraceNote {
            return appString("\(pitch.displayName), grace note, measure \(measureNumber)")
        }
        return appString("\(pitch.displayName), \(typeName) note, measure \(measureNumber)")
    }

    private static func typeName(_ type: MusicNoteType) -> String {
        switch type {
        case .whole: return appString("whole")
        case .half: return appString("half")
        case .quarter: return appString("quarter")
        case .eighth: return appString("eighth")
        case .sixteenth: return appString("16th")
        case .thirtySecond: return appString("32nd")
        case .sixtyFourth: return appString("64th")
        case .breve: return appString("breve")
        case .long: return appString("long")
        }
    }
}
