import Foundation

nonisolated struct TempoEstimate: Equatable, Sendable {
    let beatsPerMinute: Double
    /// 0...1: how well the onsets line up with that beat.
    let confidence: Double
}

/// Finds the beat she is playing at from the gaps between note starts. Each candidate tempo scores
/// by how closely the gaps are whole beats or simple fractions and multiples of one.
nonisolated enum TempoEstimator {
    /// Gap lengths in beats that count, with how much each is trusted (a beat itself most).
    private static let allowedGapsInBeats: [(beats: Double, weight: Double)] = [
        (1, 1.0), (2, 0.9), (0.5, 0.7), (4, 0.7), (1.5, 0.6), (3, 0.6)
    ]

    static func estimate(onsetTimes: [Double], minimumBPM: Double = 40, maximumBPM: Double = 200) -> TempoEstimate? {
        guard onsetTimes.count >= 4 else { return nil }
        let sorted = onsetTimes.sorted()
        // Gaps between neighbours and between every other note, so a missed onset does not break the match.
        var gaps: [Double] = []
        for index in 1..<sorted.count { gaps.append(sorted[index] - sorted[index - 1]) }
        for index in 2..<sorted.count { gaps.append(sorted[index] - sorted[index - 2]) }
        gaps = gaps.filter { $0 > 0.05 }
        guard !gaps.isEmpty else { return nil }

        var best: (bpm: Double, score: Double)?
        var bpm = minimumBPM
        while bpm <= maximumBPM {
            let beat = 60 / bpm
            var score = 0.0
            for gap in gaps {
                var bestForGap = 0.0
                for allowed in allowedGapsInBeats {
                    let expected = allowed.beats * beat
                    let relativeError = abs(gap - expected) / expected
                    bestForGap = max(bestForGap, allowed.weight * max(0, 1 - relativeError / 0.08))
                }
                score += bestForGap
            }
            if best == nil || score > best!.score { best = (bpm, score) }
            bpm += 0.5
        }
        guard let best, best.score > 0 else { return nil }
        return TempoEstimate(beatsPerMinute: best.bpm, confidence: min(1, best.score / Double(gaps.count)))
    }
}
