import Foundation

/// Unfolds repeat signs and first/second endings into the order measures are
/// actually played, so Play Along and score playback follow the same path.
/// (D.C./D.S./coda jumps are not handled yet; see the Music plan.)
nonisolated enum PlaybackOrder {
    /// Returns measure indices in played order.
    /// - Parameter measures: the measures of one part.
    static func measureIndices(for measures: [MusicMeasure]) -> [Int] {
        var order: [Int] = []
        var measureIndex = 0
        var repeatStartIndex = 0
        var passNumber = 1
        var justJumpedBack = false
        // Safety valve against malformed repeat data looping forever.
        let maximumPlayedMeasures = max(measures.count, 1) * 50

        while measureIndex < measures.count, order.count < maximumPlayedMeasures {
            let measure = measures[measureIndex]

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

            order.append(measureIndex)

            if measure.endsRepeat, passNumber < measure.repeatPlayCount {
                passNumber += 1
                measureIndex = repeatStartIndex
                justJumpedBack = true
                continue
            }
            measureIndex += 1
        }
        return order
    }
}
