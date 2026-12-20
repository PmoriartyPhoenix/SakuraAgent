import Foundation
import CoreGraphics

/// Marks attached to individual notes: articulations, ornaments, fermatas,
/// finger numbers, arpeggios, tremolo slashes, grace-note slashes, breath
/// marks, and glissando lines.
nonisolated extension ScoreLayoutBuilder {
    /// A glyph whose visual center is at (`centerX`, `centerY`), found from the font's own outline.
    func centeredGlyph(_ codepoint: UInt32, centerX: Double, centerY: Double, scale: Double = 1) -> PlacedGlyph {
        guard let bounds = MusicFontGlyphs.shared.path(for: codepoint)?.boundingBoxOfPath, !bounds.isNull else {
            return PlacedGlyph(codepoint: codepoint, x: centerX, y: centerY, scale: scale)
        }
        return PlacedGlyph(
            codepoint: codepoint, x: centerX - Double(bounds.midX) * scale,
            y: centerY + Double(bounds.midY) * scale, scale: scale
        )
    }

    mutating func placeNoteMarks(
        units: [NotationUnit], measure: MusicMeasure, plan: MeasurePlan, row: StaffRow, measureIndex: Int, rowTop: Double
    ) {
        for unit in units where !unit.isRest {
            let notes = unit.noteIndices.map { measure.notes[$0] }
            if unit.isGrace {
                if notes.first?.isSlashedGrace == true, unit.needsStem { placeGraceSlash(unit: unit, rowTop: rowTop) }
                continue
            }
            let stemUp = unit.needsStem ? unit.stemUp : StaffGeometry.stemPointsUp(forNoteYs: unit.ys)
            let centerX = unit.headX + unit.headWidth / 2
            let highest = unit.ys.min() ?? 2
            let lowest = unit.ys.max() ?? 2

            var articulations: [MusicArticulation] = []
            for note in notes {
                for articulation in note.articulations where !articulations.contains(articulation) { articulations.append(articulation) }
            }
            let onNote = articulations.filter { $0 != .breathMark && $0 != .caesura }

            // Articulations sit on the notehead side (opposite the stem), one step apart.
            // `slot` counts how many things are already stacked on that side.
            var slotAbove = 0
            var slotBelow = 0
            for articulation in onNote {
                let codepoint = Self.articulationCodepoint(articulation, above: stemUp ? false : true)
                let y = stemUp ? lowest + 1.0 + Double(slotBelow) : highest - 1.0 - Double(slotAbove)
                if stemUp { slotBelow += 1 } else { slotAbove += 1 }
                layout.glyphs.append(centeredGlyph(codepoint, centerX: centerX, centerY: rowTop + y))
            }

            // Finger numbers: beside a chord's notes, or on the note's open side for a single note.
            let fingered = unit.noteIndices.indices.filter { notes[$0].fingering != nil }
            if fingered.count == 1, unit.noteIndices.count == 1, let text = notes[fingered[0]].fingering {
                let y = stemUp ? lowest + 1.2 + Double(slotBelow) : highest - 1.2 - Double(slotAbove)
                if stemUp { slotBelow += 1 } else { slotAbove += 1 }
                placeFingering(text, centerX: centerX, centerY: rowTop + y)
            } else {
                // Left of the chord, at each note's height, clear of accidentals.
                let hasAccidental = unit.noteIndices.contains {
                    plan.displayedAccidentals[ScoreNoteID(partIndex: row.partIndex, measureIndex: measureIndex, noteIndex: $0)] != nil
                }
                let x = unit.headX - 0.9 - (hasAccidental ? 1.2 : 0)
                for local in fingered {
                    if let text = notes[local].fingering { placeFingering(text, centerX: x, centerY: rowTop + unit.ys[local]) }
                }
            }

            // Ornaments and fermatas above everything else on top.
            var ornaments: [MusicOrnament] = []
            for note in notes {
                for ornament in note.ornaments where !ornaments.contains(ornament) { ornaments.append(ornament) }
            }
            var ornamentY = min(unit.needsStem && stemUp ? unit.tipY : highest - Double(slotAbove), 0) - 1.4
            if !stemUp { ornamentY = min(highest - 1.0 - Double(slotAbove), 0) - 0.6 }
            for ornament in ornaments {
                let codepoint: UInt32
                switch ornament {
                case .trill: codepoint = SMuFL.ornamentTrill
                case .invertedMordent: codepoint = SMuFL.ornamentShortTrill
                case .mordent: codepoint = SMuFL.ornamentMordent
                case .turn: codepoint = SMuFL.ornamentTurn
                case .fermata: codepoint = SMuFL.fermataAbove
                }
                layout.glyphs.append(centeredGlyph(codepoint, centerX: centerX, centerY: rowTop + ornamentY))
                ornamentY -= 1.6
            }

            if articulations.contains(.breathMark) || articulations.contains(.caesura) {
                let codepoint = articulations.contains(.caesura) ? SMuFL.caesura : SMuFL.breathMarkComma
                layout.glyphs.append(centeredGlyph(codepoint, centerX: unit.headX + unit.headWidth + 1.4, centerY: rowTop - 0.2))
            }

            if notes.contains(where: \.isArpeggiated), unit.noteIndices.count > 1 {
                placeArpeggio(unit: unit, plan: plan, row: row, measureIndex: measureIndex, rowTop: rowTop)
            }
            if let slashes = notes.map(\.tremoloSlashes).max(), slashes > 0, unit.needsStem {
                placeTremolo(unit: unit, slashes: min(slashes, 5), stemUp: stemUp, rowTop: rowTop)
            }
        }
    }

    static func articulationCodepoint(_ articulation: MusicArticulation, above: Bool) -> UInt32 {
        switch articulation {
        case .staccato: return above ? SMuFL.staccatoAbove : SMuFL.staccatoBelow
        case .staccatissimo: return above ? SMuFL.staccatissimoAbove : SMuFL.staccatissimoBelow
        case .accent: return above ? SMuFL.accentAbove : SMuFL.accentBelow
        case .tenuto: return above ? SMuFL.tenutoAbove : SMuFL.tenutoBelow
        case .marcato: return above ? SMuFL.marcatoAbove : SMuFL.marcatoBelow
        case .breathMark: return SMuFL.breathMarkComma
        case .caesura: return SMuFL.caesura
        }
    }

    /// A small number (or "5-4" style text) drawn with the system font.
    private mutating func placeFingering(_ text: String, centerX: Double, centerY: Double) {
        let size = 1.2
        let width = size * 0.55 * Double(text.count)
        // `PlacedText` anchors at the bottom-left of the text.
        layout.texts.append(PlacedText(text: text, x: centerX - width / 2, y: centerY + size * 0.4, size: size))
    }

    /// The slash through a grace note's stem (an acciaccatura).
    private mutating func placeGraceSlash(unit: NotationUnit, rowTop: Double) {
        let y = rowTop + unit.tipY + 0.9
        layout.markingLines.append(PlacedLine(
            startX: unit.stemX - 0.7, startY: y + 0.45, endX: unit.stemX + 0.7, endY: y - 0.45, thickness: 0.12
        ))
    }

    /// The wavy vertical line to the left of a rolled chord.
    private mutating func placeArpeggio(unit: NotationUnit, plan: MeasurePlan, row: StaffRow, measureIndex: Int, rowTop: Double) {
        let hasAccidental = unit.noteIndices.contains {
            plan.displayedAccidentals[ScoreNoteID(partIndex: row.partIndex, measureIndex: measureIndex, noteIndex: $0)] != nil
        }
        let x = unit.headX - 0.5 - (hasAccidental ? 1.5 : 0)
        let top = (unit.ys.min() ?? 0) - 0.4
        let bottom = (unit.ys.max() ?? 0) + 0.4
        guard let bounds = MusicFontGlyphs.shared.path(for: SMuFL.arpeggioSegment)?.boundingBoxOfPath, bounds.height > 0 else { return }
        let segmentHeight = Double(bounds.height)
        let count = max(1, Int(((bottom - top) / segmentHeight).rounded(.up)))
        for index in 0..<count {
            // Stack from the lowest note up; a glyph's lowest point is `minY` above its baseline.
            let bottomOfSegment = bottom - Double(index) * segmentHeight
            layout.glyphs.append(PlacedGlyph(
                codepoint: SMuFL.arpeggioSegment, x: x - Double(bounds.midX), y: rowTop + bottomOfSegment + Double(bounds.minY)
            ))
        }
    }

    /// Slashes across the middle of the stem (a repeated-note tremolo).
    private mutating func placeTremolo(unit: NotationUnit, slashes: Int, stemUp: Bool, rowTop: Double) {
        let middle = (unit.stemStartY + unit.tipY) / 2
        layout.glyphs.append(centeredGlyph(SMuFL.tremoloOne + UInt32(slashes - 1), centerX: unit.stemX, centerY: rowTop + middle))
    }

    // MARK: Glissandi

    /// Straight lines from each glissando start to its end (on the same system).
    mutating func joinGlissandi() {
        struct StaffKey: Hashable { let partIndex: Int; let staffNumber: Int }
        var open: [StaffKey: PlacedHead] = [:]
        for head in heads {
            let key = StaffKey(partIndex: head.partIndex, staffNumber: head.staffNumber)
            if head.glissandoStops, let start = open.removeValue(forKey: key), start.systemIndex == head.systemIndex {
                // Leave a little room around each notehead, following the slope between them.
                let dx = head.centerX - start.centerX
                let dy = head.y - start.y
                let length = max((dx * dx + dy * dy).squareRoot(), 0.01)
                let gap = 0.9
                guard length > gap * 2 else { continue }
                let ux = dx / length
                let uy = dy / length
                layout.markingLines.append(PlacedLine(
                    startX: start.centerX + ux * gap, startY: start.y + uy * gap,
                    endX: head.centerX - ux * gap, endY: head.y - uy * gap, thickness: 0.14
                ))
            }
            if head.glissandoStarts { open[key] = head }
        }
    }

    // MARK: Trill lines

    /// A wavy line from just after a trill's "tr" to the note where the trill ends (on the same system).
    mutating func joinTrillLines() {
        struct StaffKey: Hashable { let partIndex: Int; let staffNumber: Int }
        var open: [StaffKey: PlacedHead] = [:]
        guard let bounds = MusicFontGlyphs.shared.path(for: SMuFL.trillWiggle)?.boundingBoxOfPath, bounds.width > 0 else { return }
        let step = Double(bounds.width)
        for head in heads {
            let key = StaffKey(partIndex: head.partIndex, staffNumber: head.staffNumber)
            if head.wavyLineStops, let start = open.removeValue(forKey: key), start.systemIndex == head.systemIndex {
                let y = min(start.rowTop - 1.4, start.y - 2.2)
                var x = start.centerX + 1.4
                while x + step <= head.centerX + 0.6 {
                    layout.glyphs.append(PlacedGlyph(codepoint: SMuFL.trillWiggle, x: x - Double(bounds.minX), y: y))
                    x += step
                }
            }
            if head.wavyLineStarts { open[key] = head }
        }
    }
}
