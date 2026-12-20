import Foundation

/// Unfolds repeat signs, first/second endings, and D.C./D.S./coda/fine jumps
/// into the order measures are actually played, so Play Along and score
/// playback follow the same path.
///
/// Convention used after a D.C./D.S. jump (the usual one): repeat signs are
/// not taken again, only the last ending of a repeated section is played,
/// "To Coda" jumps to the coda, and "Fine" ends the piece.
nonisolated enum PlaybackOrder {
    /// Returns measure indices in played order.
    /// - Parameter measures: the measures of one part.
    static func measureIndices(for measures: [MusicMeasure]) -> [Int] {
        var order: [Int] = []
        var measureIndex = 0
        var repeatStartIndex = 0
        var passNumber = 1
        var justJumpedBack = false
        // True once a D.C. or D.S. has been taken (each is taken only once).
        var hasTakenNavigationJump = false
        // After a jump only the final ending of a repeated section is played.
        let lastEndingNumber = measures.flatMap(\.endingNumbers).max() ?? 1
        // Safety valve against malformed repeat data looping forever.
        let maximumPlayedMeasures = max(measures.count, 1) * 50

        while measureIndex < measures.count, order.count < maximumPlayedMeasures {
            let measure = measures[measureIndex]

            if !hasTakenNavigationJump {
                // A forward repeat starts a new section, unless we just jumped back to it.
                if measure.startsRepeat, !justJumpedBack {
                    repeatStartIndex = measureIndex
                    passNumber = 1
                }
                justJumpedBack = false

                // Skip an ending that belongs to a different pass.
                if !measure.endingNumbers.isEmpty, !measure.endingNumbers.contains(passNumber) {
                    measureIndex += 1
                    continue
                }
            } else if !measure.endingNumbers.isEmpty, !measure.endingNumbers.contains(lastEndingNumber) {
                measureIndex += 1
                continue
            }

            order.append(measureIndex)

            if hasTakenNavigationJump {
                // After the jump: stop at "Fine", or leap to the coda.
                if measure.navigation.isFine { break }
                if let codaLabel = measure.navigation.toCodaLabel,
                   let codaIndex = measures.firstIndex(where: { $0.navigation.codaLabel == codaLabel }),
                   codaIndex > measureIndex {
                    measureIndex = codaIndex
                    continue
                }
                measureIndex += 1
                continue
            }

            if measure.endsRepeat, passNumber < measure.repeatPlayCount {
                passNumber += 1
                measureIndex = repeatStartIndex
                justJumpedBack = true
                continue
            }

            // D.C. goes back to the start; D.S. goes back to its segno.
            if measure.navigation.isDaCapo {
                hasTakenNavigationJump = true
                measureIndex = 0
                continue
            }
            if let segnoLabel = measure.navigation.dalSegnoLabel,
               let segnoIndex = measures.firstIndex(where: { $0.navigation.segnoLabel == segnoLabel }) {
                hasTakenNavigationJump = true
                measureIndex = segnoIndex
                continue
            }
            measureIndex += 1
        }
        return order
    }
}
