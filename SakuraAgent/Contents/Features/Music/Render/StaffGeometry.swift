import Foundation

/// Where things sit on a five-line staff. All distances are in **staff
/// spaces** (the gap between two staff lines); the top line is `y = 0` and
/// `y` grows downward, so the bottom line is `y = 4` and the middle line is 2.
nonisolated enum StaffGeometry {
    static let topLineY = 0.0
    static let bottomLineY = 4.0
    static let middleLineY = 2.0

    // MARK: Clefs and pitch positions

    /// Absolute diatonic position (C0 = 0) of the staff's top line for `clef`.
    static func topLineDiatonicPosition(for clef: MusicClef) -> Int {
        // The note the clef is named after: G4 for a G clef, F3 for F, C4 for C.
        let referenceNotePosition: Int
        switch clef.sign {
        case "F": referenceNotePosition = 3 * 7 + 3
        case "C": referenceNotePosition = 4 * 7 + 0
        default: referenceNotePosition = 4 * 7 + 4 // G clef, and percussion drawn like treble
        }
        // The clef's `line` counts from the bottom (1) to the top (5).
        let bottomLinePosition = referenceNotePosition - 2 * (clef.line - 1)
        return bottomLinePosition + 8
    }

    /// Vertical position of a pitch on a staff with `clef`.
    static func y(for pitch: MusicPitch, clef: MusicClef) -> Double {
        Double(topLineDiatonicPosition(for: clef) - pitch.diatonicPosition) * 0.5
    }

    /// Y positions of the ledger lines needed to reach a note at `noteY`
    /// (none while the note is inside the staff or just touching it).
    static func ledgerLineYs(forNoteY noteY: Double) -> [Double] {
        var positions: [Double] = []
        if noteY < topLineY - 0.25 {
            var lineY = topLineY - 1
            while lineY >= noteY - 0.25 {
                positions.append(lineY)
                lineY -= 1
            }
        } else if noteY > bottomLineY + 0.25 {
            var lineY = bottomLineY + 1
            while lineY <= noteY + 0.25 {
                positions.append(lineY)
                lineY += 1
            }
        }
        return positions
    }

    // MARK: Key signatures

    private static let sharpLetterOrder: [MusicPitchStep] = [.f, .c, .g, .d, .a, .e, .b]
    private static let flatLetterOrder: [MusicPitchStep] = [.b, .e, .a, .d, .g, .c, .f]

    /// The accidental a key signature applies to a letter name: +1, -1 or 0.
    static func keySignatureAlter(for step: MusicPitchStep, fifths: Int) -> Int {
        if fifths > 0, sharpLetterOrder.prefix(min(fifths, 7)).contains(step) { return 1 }
        if fifths < 0, flatLetterOrder.prefix(min(-fifths, 7)).contains(step) { return -1 }
        return 0
    }

    /// Where each accidental of a key signature is drawn, left to right.
    static func keySignatureAccidentals(fifths: Int, clef: MusicClef) -> [(isSharp: Bool, y: Double)] {
        let count = min(abs(fifths), 7)
        guard count > 0 else { return [] }
        let isSharp = fifths > 0
        // Diatonic positions in the conventional layout for each clef.
        let positions: [Int]
        switch (clef.sign, isSharp) {
        case ("F", true): positions = [24, 28, 25, 29, 26, 30, 27]
        case ("F", false): positions = [20, 23, 19, 22, 18, 21, 24]
        case ("C", true): positions = [31, 28, 32, 29, 26, 30, 27]
        case ("C", false): positions = [27, 30, 26, 29, 25, 28, 24]
        case (_, true): positions = [38, 35, 39, 36, 33, 37, 34]
        case (_, false): positions = [34, 37, 33, 36, 32, 35, 31]
        }
        let topLine = topLineDiatonicPosition(for: clef)
        return positions.prefix(count).map { (isSharp, Double(topLine - $0) * 0.5) }
    }

    // MARK: Stems

    /// Whether a stem points up for notes at `noteYs`: notes in the lower half
    /// get stems up, notes in the upper half stems down, and the middle line
    /// goes down (the common engraving rule, based on the note farthest from
    /// the middle line).
    static func stemPointsUp(forNoteYs noteYs: [Double]) -> Bool {
        guard let highestY = noteYs.min(), let lowestY = noteYs.max() else { return false }
        let distanceBelowMiddle = lowestY - middleLineY
        let distanceAboveMiddle = middleLineY - highestY
        return distanceBelowMiddle > distanceAboveMiddle
    }
}
