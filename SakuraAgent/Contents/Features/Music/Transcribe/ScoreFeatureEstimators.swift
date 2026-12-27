import Foundation

/// Guesses the key from which pitch classes the notes use (Krumhansl–Schmuckler): each of the 24 keys has
/// a typical profile of how much each pitch class is used, and the closest match wins.
nonisolated enum KeyEstimator {
    private static let majorProfile: [Double] = [6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88]
    private static let minorProfile: [Double] = [6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17]
    /// Sharps (+) or flats (−) in the major key on each pitch class from C.
    private static let majorKeyFifths = [0, -5, 2, -3, 4, -1, 6, 1, -4, 3, -2, 5]

    /// The key signature (sharps positive, flats negative) of the best-matching key. A minor key gets its
    /// relative major's signature. Returns 0 when there are no notes.
    static func keyFifths(for notes: [(midiNumber: Int, duration: Double)]) -> Int {
        var usage = [Double](repeating: 0, count: 12)
        for note in notes { usage[((note.midiNumber % 12) + 12) % 12] += max(note.duration, 0.01) }
        guard usage.reduce(0, +) > 0 else { return 0 }

        var best: (score: Double, fifths: Int)?
        for tonic in 0..<12 {
            for (profile, isMinor) in [(majorProfile, false), (minorProfile, true)] {
                let rotated = (0..<12).map { profile[($0 - tonic + 12) % 12] }
                let score = correlation(usage, rotated)
                let majorTonic = isMinor ? (tonic + 3) % 12 : tonic
                if best == nil || score > best!.score { best = (score, majorKeyFifths[majorTonic]) }
            }
        }
        return best?.fifths ?? 0
    }

    private static func correlation(_ first: [Double], _ second: [Double]) -> Double {
        let meanFirst = first.reduce(0, +) / Double(first.count)
        let meanSecond = second.reduce(0, +) / Double(second.count)
        var covariance = 0.0, varianceFirst = 0.0, varianceSecond = 0.0
        for index in first.indices {
            let a = first[index] - meanFirst, b = second[index] - meanSecond
            covariance += a * b
            varianceFirst += a * a
            varianceSecond += b * b
        }
        let divisor = (varianceFirst * varianceSecond).squareRoot()
        return divisor > 0 ? covariance / divisor : 0
    }
}

nonisolated struct EstimatedMeter: Equatable, Sendable {
    var beatsPerMeasure: Int
    /// Length of an incomplete first measure, in beats (0 for none).
    var pickupBeats: Int
}

/// Chooses 4/4 or 3/4 from where the heavy beats fall: long notes and low notes tend to start a measure.
/// 4/4 is the default; 3/4 (and a pickup) only when the evidence is clearly better than for 4/4 (or no pickup).
nonisolated enum MeterEstimator {
    static let minimumBeats = 8
    /// How much better a different answer must score than the default.
    static let requiredAdvantage = 1.25

    /// - Parameter notes: start and length of each note in beats, with its pitch.
    static func estimate(notes: [(startBeat: Double, lengthBeats: Double, midiNumber: Int)]) -> EstimatedMeter {
        let fallback = EstimatedMeter(beatsPerMeasure: 4, pickupBeats: 0)
        // Weight at each whole beat; notes between beats do not count towards the accent pattern.
        var weights: [Int: Double] = [:]
        for note in notes {
            let beat = Int(note.startBeat.rounded())
            guard abs(note.startBeat - Double(beat)) <= 0.2, beat >= 0 else { continue }
            weights[beat, default: 0] += 1 + min(note.lengthBeats, 2) + (note.midiNumber < 55 ? 1 : 0)
        }
        guard let lastBeat = weights.keys.max(), lastBeat + 1 >= minimumBeats else { return fallback }
        let beatWeights = (0...lastBeat).map { weights[$0] ?? 0 }
        let overallMean = beatWeights.reduce(0, +) / Double(beatWeights.count)
        guard overallMean > 0 else { return fallback }

        /// Accent strength (downbeat mean over overall mean) for each phase of a measure length.
        func accents(measureLength: Int) -> [Double] {
            (0..<measureLength).map { phase in
                let downbeats = stride(from: phase, to: beatWeights.count, by: measureLength).map { beatWeights[$0] }
                return downbeats.isEmpty ? 0 : (downbeats.reduce(0, +) / Double(downbeats.count)) / overallMean
            }
        }
        let threeAccents = accents(measureLength: 3)
        let fourAccents = accents(measureLength: 4)
        let beatsPerMeasure = (threeAccents.max() ?? 0) > (fourAccents.max() ?? 0) * requiredAdvantage ? 3 : 4
        let chosen = beatsPerMeasure == 3 ? threeAccents : fourAccents
        guard let bestPhase = chosen.indices.max(by: { chosen[$0] < chosen[$1] }) else { return fallback }
        let hasPickup = bestPhase != 0 && chosen[bestPhase] > chosen[0] * requiredAdvantage
        return EstimatedMeter(beatsPerMeasure: beatsPerMeasure, pickupBeats: hasPickup ? bestPhase : 0)
    }
}
