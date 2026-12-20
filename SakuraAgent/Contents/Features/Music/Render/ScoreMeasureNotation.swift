import Foundation
import CoreGraphics

/// A note, chord or rest of one voice on one staff, with the numbers
/// needed to engrave it.
nonisolated struct NotationUnit {
    /// Indices into the measure's `notes` (several for a chord).
    var noteIndices: [Int]
    let startDivision: Int
    let startQuarter: Double
    let endQuarter: Double
    let voice: Int
    let isGrace: Bool
    /// A small cue note (drawn smaller, not played).
    var isCue = false
    let isRest: Bool
    let type: MusicNoteType
    let dotCount: Int
    /// Staff y (local to the staff, top line = 0) of each note, parallel to `noteIndices`.
    var ys: [Double] = []
    var stemUp = false
    var headX = 0.0
    var headWidth = SMuFL.blackNoteheadWidth
    var stemX = 0.0
    var stemStartY = 0.0
    var tipY = 0.0
    /// 0 = no flag or beam, 1 = eighth, 2 = sixteenth, 3 = 32nd, 4 = 64th.
    var beamLevel = 0

    var needsStem: Bool { !isRest && type != .whole && type != .breve && type != .long }
}

/// Neighbouring short notes joined by a beam (indices into the units of one staff and measure).
nonisolated struct BeamGroup {
    let unitIndices: [Int]
}

nonisolated extension ScoreLayoutBuilder {
    // MARK: Entry point

    /// Engraves the notes and rests of one staff in one measure.
    mutating func placeNotation(
        row: StaffRow, measureIndex: Int, plan: MeasurePlan, columnStarts: [Int: Double],
        contentLeft: Double, contentWidth: Double, rowTop: Double, systemIndex: Int
    ) {
        let part = score.parts[row.partIndex]
        guard part.measures.indices.contains(measureIndex) else { return }
        let measure = part.measures[measureIndex]
        let clef = measure.clefsByStaff[row.staffNumber] ?? .treble
        let divisionsPerQuarter = Double(max(measure.divisionsPerQuarter, 1))

        // A "repeat the previous measure" sign stands in for the notes.
        if measure.measureRepeatSlashes > 0, !measure.notes.contains(where: { !$0.isRest }) {
            let codepoint = measure.measureRepeatSlashes >= 2 ? SMuFL.repeatTwoBars : SMuFL.repeatOneBar
            layout.glyphs.append(centeredGlyph(codepoint, centerX: contentLeft + contentWidth / 2, centerY: rowTop + 2))
            return
        }
        // A merged multi-measure rest: a thick bar on the middle line with the count above.
        if let count = plan.multiRestCount {
            let left = contentLeft + 1.2
            let right = contentLeft + contentWidth - 1.2
            let y = rowTop + 2
            layout.markingLines.append(PlacedLine(startX: left, startY: y, endX: right, endY: y, thickness: 0.9))
            for x in [left, right] {
                layout.markingLines.append(PlacedLine(startX: x, startY: y - 0.9, endX: x, endY: y + 0.9, thickness: 0.16))
            }
            if row.staffNumber == 1 {
                layout.texts.append(PlacedText(text: String(count), x: (left + right) / 2 - 0.5, y: rowTop - 0.8, size: 1.8, style: .bold))
            }
            return
        }
        // The first measure of a multi-measure rest shows how many measures it lasts.
        if let count = measure.multipleRestCount, count > 1, row.staffNumber == 1 {
            layout.texts.append(PlacedText(text: String(count), x: contentLeft + contentWidth / 2 - 0.4, y: rowTop - 0.8, size: 1.6, style: .bold))
        }

        beamGroups = []
        var units = makeUnits(measure: measure, staffNumber: row.staffNumber, divisionsPerQuarter: divisionsPerQuarter)
        guard !units.isEmpty else { return }

        // Vertical positions and horizontal slots.
        var graceOrdinalByKey: [Int: Int] = [:]
        for unitIndex in units.indices {
            let unit = units[unitIndex]
            let key = Int((unit.startQuarter * 10080).rounded())
            let column = plan.columns.first { $0.key == key }
            let columnStart = columnStarts[key] ?? contentLeft
            if unit.isGrace {
                let ordinal = graceOrdinalByKey[key, default: 0]
                graceOrdinalByKey[key] = ordinal + 1
                units[unitIndex].headX = columnStart + 1.4 * Double(ordinal)
            } else {
                units[unitIndex].headX = columnStart + 1.4 * Double(column?.graceCount ?? 0) + (column?.accidentalSpace ?? 0)
            }
            if !unit.isRest {
                units[unitIndex].ys = unit.noteIndices.map { noteIndex in
                    let note = measure.notes[noteIndex]
                    // Under an octave bracket the note is written higher or lower than it sounds.
                    return note.pitch.map {
                        StaffGeometry.y(
                            for: MusicPitch(step: $0.step, alter: $0.alter, octave: $0.octave + note.writtenOctaveOffset),
                            clef: clef
                        )
                    } ?? StaffGeometry.middleLineY
                }
            }
            let headScale = unit.isGrace || unit.isCue ? 0.66 : 1.0
            units[unitIndex].headWidth = (unit.type == .whole || unit.type == .breve || unit.type == .long
                ? SMuFL.wholeNoteheadWidth : SMuFL.blackNoteheadWidth) * headScale
        }

        decideStemDirectionsAndBeams(units: &units, measure: measure)
        let flips = flippedHeads(units: units)

        for unitIndex in units.indices {
            if units[unitIndex].isRest {
                placeRest(
                    unit: units[unitIndex], measure: measure, measureIndex: measureIndex, row: row,
                    contentLeft: contentLeft, contentWidth: contentWidth, unitCount: units.count, rowTop: rowTop,
                    isMultiVoice: Set(units.map(\.voice)).count > 1, voiceRank: voiceRank(of: units[unitIndex].voice, in: units)
                )
            } else {
                placePitchedUnit(
                    unit: units[unitIndex], flippedLocalIndices: flips[unitIndex] ?? [], measure: measure,
                    measureIndex: measureIndex, row: row, plan: plan, rowTop: rowTop, systemIndex: systemIndex
                )
            }
        }
        placeStemsFlagsAndBeams(units: units, rowTop: rowTop)
        placeNoteMarks(units: units, measure: measure, plan: plan, row: row, measureIndex: measureIndex, rowTop: rowTop)
        placeTupletMarks(units: units, measure: measure, rowTop: rowTop)
        placeTwoNoteTremolos(units: units, measure: measure, rowTop: rowTop)
    }

    // MARK: Building units

    private func makeUnits(measure: MusicMeasure, staffNumber: Int, divisionsPerQuarter: Double) -> [NotationUnit] {
        let noteIndices = measure.notes.indices
            .filter { measure.notes[$0].staffNumber == staffNumber }
            .sorted { (measure.notes[$0].startDivision, $0) < (measure.notes[$1].startDivision, $1) }

        var units: [NotationUnit] = []
        var lastUnitIndexByVoice: [Int: Int] = [:]
        for noteIndex in noteIndices {
            let note = measure.notes[noteIndex]
            if note.isChordMember, let unitIndex = lastUnitIndexByVoice[note.voice] {
                units[unitIndex].noteIndices.append(noteIndex)
                continue
            }
            let duration = Double(note.durationDivisions) / divisionsPerQuarter
            let startQuarter = Double(note.startDivision) / divisionsPerQuarter
            units.append(NotationUnit(
                noteIndices: [noteIndex], startDivision: note.startDivision, startQuarter: startQuarter,
                endQuarter: startQuarter + duration, voice: note.voice, isGrace: note.isGraceNote,
                isRest: note.isRest, type: Self.resolvedType(of: note, durationInQuarters: duration),
                dotCount: note.dotCount
            ))
            units[units.count - 1].isCue = note.isCue
            lastUnitIndexByVoice[note.voice] = units.count - 1
        }
        return units
    }

    /// The written note shape; guessed from the duration when the file gave none.
    static func resolvedType(of note: MusicNote, durationInQuarters: Double) -> MusicNoteType {
        if let type = note.noteType { return type }
        switch durationInQuarters {
        case 4...: return .whole
        case 2..<4: return .half
        case 1..<2: return .quarter
        case 0.5..<1: return .eighth
        case 0.25..<0.5: return .sixteenth
        default: return .thirtySecond
        }
    }

    private static func beamLevel(of type: MusicNoteType) -> Int {
        switch type {
        case .eighth: return 1
        case .sixteenth: return 2
        case .thirtySecond: return 3
        case .sixtyFourth: return 4
        default: return 0
        }
    }

    private func voiceRank(of voice: Int, in units: [NotationUnit]) -> Int {
        Array(Set(units.map(\.voice))).sorted().firstIndex(of: voice) ?? 0
    }

    // MARK: Stems and beams

    /// Sets each unit's stem direction and stem tips, fitting beams to groups.
    private mutating func decideStemDirectionsAndBeams(units: inout [NotationUnit], measure: MusicMeasure) {
        let voices = Array(Set(units.map(\.voice))).sorted()
        let isMultiVoice = voices.count > 1
        let beatQuarters = Self.beamGroupLengthInQuarters(beats: measure.beatsPerMeasure, unit: measure.beatUnit)

        for voice in voices {
            let voiceUnitIndices = units.indices.filter { units[$0].voice == voice && !units[$0].isGrace }
            let rank = voices.firstIndex(of: voice) ?? 0

            // Group neighbouring short notes that share a beat.
            var groups: [[Int]] = []
            var current: [Int] = []
            func flushGroup() {
                if current.count >= 2 { groups.append(current) }
                current = []
            }
            for unitIndex in voiceUnitIndices {
                let level = Self.beamLevel(of: units[unitIndex].type)
                units[unitIndex].beamLevel = (units[unitIndex].isRest ? 0 : level)
                guard units[unitIndex].beamLevel > 0 else { flushGroup(); continue }
                if let previousIndex = current.last {
                    let previous = units[previousIndex]
                    let sameBeat = Int((previous.startQuarter / beatQuarters + 1e-6).rounded(.down))
                        == Int((units[unitIndex].startQuarter / beatQuarters + 1e-6).rounded(.down))
                    let adjacent = abs(previous.endQuarter - units[unitIndex].startQuarter) < 0.001
                    if !(sameBeat && adjacent) { flushGroup() }
                }
                current.append(unitIndex)
            }
            flushGroup()

            // Stem direction: by voice when several share the staff, otherwise by position.
            let beamedIndices = Set(groups.flatMap { $0 })
            for group in groups {
                let allYs = group.flatMap { units[$0].ys }
                let up = isMultiVoice ? rank % 2 == 0 : StaffGeometry.stemPointsUp(forNoteYs: allYs)
                for unitIndex in group { units[unitIndex].stemUp = up }
            }
            for unitIndex in voiceUnitIndices where !beamedIndices.contains(unitIndex) && !units[unitIndex].isRest {
                units[unitIndex].stemUp = isMultiVoice ? rank % 2 == 0 : StaffGeometry.stemPointsUp(forNoteYs: units[unitIndex].ys)
            }
            beamGroups.append(contentsOf: groups.map { BeamGroup(unitIndices: $0) })
        }
        for unitIndex in units.indices where units[unitIndex].isGrace && !units[unitIndex].isRest {
            units[unitIndex].stemUp = true
            units[unitIndex].beamLevel = Self.beamLevel(of: units[unitIndex].type)
        }
        updateStemGeometry(units: &units)
        fitBeams(units: &units)
    }

    /// Length, in quarter notes, of the span that short notes are beamed across.
    static func beamGroupLengthInQuarters(beats: Int, unit: Int) -> Double {
        if unit == 8 { return 1.5 }
        return max(4.0 / Double(max(unit, 1)), 0.5)
    }

    /// Stem x position and natural stem tip for every stemmed unit.
    private func updateStemGeometry(units: inout [NotationUnit]) {
        for index in units.indices where units[index].needsStem {
            var unit = units[index]
            let headWidth = unit.headWidth
            let hasFlippedHead = Self.flippedLocalIndices(for: unit).isEmpty == false
            let normalX = unit.headX + (!unit.stemUp && hasFlippedHead ? headWidth : 0)
            unit.stemX = unit.stemUp
                ? normalX + headWidth - SMuFL.stemThickness / 2
                : normalX + SMuFL.stemThickness / 2
            let lowestY = unit.ys.max() ?? 2
            let highestY = unit.ys.min() ?? 2
            let stemLength = unit.isGrace ? 2.5 : SMuFL.defaultStemLength
            if unit.stemUp {
                unit.stemStartY = lowestY
                unit.tipY = min(highestY - stemLength, StaffGeometry.middleLineY)
            } else {
                unit.stemStartY = highestY
                unit.tipY = max(lowestY + stemLength, StaffGeometry.middleLineY)
            }
            units[index] = unit
        }
    }

    /// Slants each beam along the notes it joins, keeping every stem long enough.
    private mutating func fitBeams(units: inout [NotationUnit]) {
        for group in beamGroups {
            guard let firstIndex = group.unitIndices.first, let lastIndex = group.unitIndices.last else { continue }
            let first = units[firstIndex]
            let last = units[lastIndex]
            let up = first.stemUp
            let span = max(last.stemX - first.stemX, 0.01)
            // Follow the melody a little, but never steeper than 1 space per 4.
            let slope = max(-0.25, min(0.25, (last.tipY - first.tipY) / span * 0.5))
            var firstTip = first.tipY
            // Shift the line so no stem is shorter than the minimum.
            let minimumStem = 2.6
            for unitIndex in group.unitIndices {
                let unit = units[unitIndex]
                let beamY = firstTip + slope * (unit.stemX - first.stemX)
                if up {
                    let limit = (unit.ys.min() ?? 2) - minimumStem
                    if beamY > limit { firstTip -= beamY - limit }
                } else {
                    let limit = (unit.ys.max() ?? 2) + minimumStem
                    if beamY < limit { firstTip += limit - beamY }
                }
            }
            for unitIndex in group.unitIndices {
                units[unitIndex].tipY = firstTip + slope * (units[unitIndex].stemX - first.stemX)
            }
        }
    }

    // MARK: Chord head flipping

    /// For a chord's second intervals: which noteheads move to the other side of the stem.
    static func flippedLocalIndices(for unit: NotationUnit) -> Set<Int> {
        guard unit.ys.count > 1 else { return [] }
        // Walk away from the stem's start: bottom-up for stems up, top-down for stems down.
        let order = unit.ys.indices.sorted { unit.stemUp ? unit.ys[$0] > unit.ys[$1] : unit.ys[$0] < unit.ys[$1] }
        var flipped = Set<Int>()
        var previousY: Double?
        var previousWasFlipped = false
        for local in order {
            if let previousY, abs(previousY - unit.ys[local]) <= 0.5 + 0.001, !previousWasFlipped {
                flipped.insert(local)
                previousWasFlipped = true
            } else {
                previousWasFlipped = false
            }
            previousY = unit.ys[local]
        }
        return flipped
    }

    private func flippedHeads(units: [NotationUnit]) -> [Int: Set<Int>] {
        var result: [Int: Set<Int>] = [:]
        for index in units.indices where !units[index].isRest {
            result[index] = Self.flippedLocalIndices(for: units[index])
        }
        return result
    }
}
