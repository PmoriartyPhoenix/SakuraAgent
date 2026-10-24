import CoreGraphics
import Foundation

/// A self-contained implementation of the $P point-cloud gesture recognizer
/// (Vatavu, Anthony & Wobbrock, "$P: A New Multi-Touch Gesture Recognizer",
/// ICMI 2012). Chosen over $1/$N because it treats a gesture as an unordered
/// *cloud* of points rather than an ordered path: it doesn't care which
/// stroke was drawn first or which direction a stroke went, which is exactly
/// what's needed for symbols people draw inconsistently — `×` as two crossed
/// strokes in either order, `÷`/`=`/`≠` as a line plus dots or a second line
/// drawn above or below the first, `∫` as one stroke some people start at the
/// top and others at the bottom.
///
/// No bundled handwriting-recognition module (PencilKit's `PKStrokeRecognizer`
/// included — see `EquationInputCoordinator`'s header comment) covers
/// hand-drawn math glyphs, so this is a from-scratch, dependency-free
/// implementation rather than a wrapper around an existing one.
nonisolated enum PointCloudRecognizer {
    /// Every template and every freshly-drawn candidate is resampled to
    /// exactly this many points before matching, per the $P algorithm.
    static let resampledPointCount = 32

    /// The side length, in normalized units, every cloud is scaled into
    /// before matching — arbitrary but must match between templates and
    /// candidates, which `normalizedCloud(fromStrokes:)` guarantees since
    /// it's the only place either is produced.
    private static let referenceSquareSize: CGFloat = 250

    struct Template {
        let symbol: String
        let points: [CloudPoint]
    }

    struct Candidate: Equatable {
        let symbol: String
        /// Higher is better, scaled 0...1 relative to the worst-matching
        /// template in this call — a ranking signal for the candidate bar,
        /// not an absolute confidence.
        let score: Double
    }

    struct CloudPoint: Equatable, Sendable {
        var x: CGFloat
        var y: CGFloat
        /// Which input stroke this point came from. Preserved through
        /// resampling so interpolation never bridges across a pen-lift.
        var strokeIndex: Int
    }

    /// Builds a template from raw strokes once, ahead of time — see
    /// `MathSymbolTemplates`, which calls this for every hand-authored
    /// example at startup (cheap: 32 points, done once per template, not
    /// per recognition).
    static func makeTemplate(symbol: String, strokes: [[CGPoint]]) -> Template {
        Template(symbol: symbol, points: normalizedCloud(fromStrokes: strokes))
    }

    /// Ranks every template against the just-drawn `strokes`, best first.
    /// Multiple templates sharing a symbol (a symbol can have several
    /// authored variants) collapse to that symbol's single best-matching
    /// distance before scoring.
    static func recognize(strokes: [[CGPoint]], templates: [Template]) -> [Candidate] {
        guard strokes.contains(where: { $0.count > 1 }), !templates.isEmpty else { return [] }
        let candidateCloud = normalizedCloud(fromStrokes: strokes)

        var bestDistanceBySymbol: [String: CGFloat] = [:]
        for template in templates {
            let distance = greedyCloudMatch(candidateCloud, template.points)
            if let existing = bestDistanceBySymbol[template.symbol] {
                bestDistanceBySymbol[template.symbol] = min(existing, distance)
            } else {
                bestDistanceBySymbol[template.symbol] = distance
            }
        }

        let worst = bestDistanceBySymbol.values.max() ?? 1
        return bestDistanceBySymbol
            .map { symbol, distance in
                Candidate(symbol: symbol, score: worst > 0 ? Double(1 - distance / worst) : 1)
            }
            .sorted { $0.score > $1.score }
    }

    // MARK: - Cloud construction (shared by templates and live candidates)

    static func normalizedCloud(fromStrokes strokes: [[CGPoint]]) -> [CloudPoint] {
        let tagged = strokes.enumerated().flatMap { index, points in
            points.map { CloudPoint(x: $0.x, y: $0.y, strokeIndex: index) }
        }
        guard tagged.count > 1 else { return tagged }
        let resampled = resample(tagged, to: resampledPointCount)
        let scaled = scaleToSquare(resampled, size: referenceSquareSize)
        return translateToCentroid(scaled)
    }

    private static func distance(_ a: CloudPoint, _ b: CloudPoint) -> CGFloat {
        hypot(a.x - b.x, a.y - b.y)
    }

    private static func pathLength(_ points: [CloudPoint]) -> CGFloat {
        guard points.count > 1 else { return 0 }
        var total: CGFloat = 0
        for i in 1..<points.count where points[i].strokeIndex == points[i - 1].strokeIndex {
            total += distance(points[i], points[i - 1])
        }
        return total
    }

    /// Resamples the combined, stroke-tagged point sequence to exactly `n`
    /// points spaced evenly along cumulative path length, never
    /// interpolating across a stroke boundary (a pen-lift is a hard break,
    /// not a straight line between strokes).
    private static func resample(_ points: [CloudPoint], to n: Int) -> [CloudPoint] {
        let totalLength = pathLength(points)
        guard totalLength > 0 else {
            return Array(repeating: points[0], count: n)
        }
        let interval = totalLength / CGFloat(n - 1)
        var working = points
        var result: [CloudPoint] = [points[0]]
        var accumulated: CGFloat = 0
        var i = 1
        while i < working.count, result.count < n {
            let previous = working[i - 1]
            let current = working[i]
            guard previous.strokeIndex == current.strokeIndex else {
                result.append(current)
                accumulated = 0
                i += 1
                continue
            }
            let segmentLength = distance(previous, current)
            if segmentLength > 0, accumulated + segmentLength >= interval {
                let t = (interval - accumulated) / segmentLength
                let newPoint = CloudPoint(
                    x: previous.x + t * (current.x - previous.x),
                    y: previous.y + t * (current.y - previous.y),
                    strokeIndex: current.strokeIndex
                )
                result.append(newPoint)
                working.insert(newPoint, at: i)
                accumulated = 0
            } else {
                accumulated += segmentLength
            }
            i += 1
        }
        // Floating-point rounding can leave the walk one point short.
        while result.count < n, let last = result.last {
            result.append(last)
        }
        return result
    }

    private static func scaleToSquare(_ points: [CloudPoint], size: CGFloat) -> [CloudPoint] {
        guard let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
              let minY = points.map(\.y).min(), let maxY = points.map(\.y).max()
        else { return points }
        let width = max(maxX - minX, 0.0001)
        let height = max(maxY - minY, 0.0001)
        return points.map {
            CloudPoint(x: ($0.x - minX) / width * size, y: ($0.y - minY) / height * size, strokeIndex: $0.strokeIndex)
        }
    }

    private static func translateToCentroid(_ points: [CloudPoint]) -> [CloudPoint] {
        guard !points.isEmpty else { return points }
        let centroidX = points.map(\.x).reduce(0, +) / CGFloat(points.count)
        let centroidY = points.map(\.y).reduce(0, +) / CGFloat(points.count)
        return points.map { CloudPoint(x: $0.x - centroidX, y: $0.y - centroidY, strokeIndex: $0.strokeIndex) }
    }

    // MARK: - Greedy cloud matching

    /// The $P "Greedy Cloud Match": tries every rotation of the matching
    /// start index (cheap at 32 points — a handful of milliseconds even
    /// across several dozen templates) and keeps the lowest-cost pairing in
    /// either direction, since neither cloud's point order is meaningful on
    /// its own.
    private static func greedyCloudMatch(_ cloud1: [CloudPoint], _ cloud2: [CloudPoint]) -> CGFloat {
        let n = min(cloud1.count, cloud2.count)
        guard n > 0 else { return .greatestFiniteMagnitude }
        var minDistance = CGFloat.greatestFiniteMagnitude
        for start in 0..<n {
            minDistance = min(minDistance, cloudDistance(cloud1, cloud2, start: start))
            minDistance = min(minDistance, cloudDistance(cloud2, cloud1, start: start))
        }
        return minDistance
    }

    /// Greedily pairs each point of `points1` (visited starting at `start`,
    /// wrapping around) with its nearest still-unmatched point in `points2`.
    /// Pairs found earlier in the visiting order are weighted more heavily,
    /// per the original algorithm, so a good match near the chosen `start`
    /// index counts for more than one found last out of desperation.
    private static func cloudDistance(_ points1: [CloudPoint], _ points2: [CloudPoint], start: Int) -> CGFloat {
        var matched = Array(repeating: false, count: points2.count)
        var sum: CGFloat = 0
        var index = start
        for step in 0..<points1.count {
            var minDistance = CGFloat.greatestFiniteMagnitude
            var minIndex = -1
            for j in 0..<points2.count where !matched[j] {
                let d = distance(points1[index], points2[j])
                if d < minDistance {
                    minDistance = d
                    minIndex = j
                }
            }
            guard minIndex >= 0 else { break }
            matched[minIndex] = true
            let weight = 1 - CGFloat(step) / CGFloat(points1.count)
            sum += weight * minDistance
            index = (index + 1) % points1.count
        }
        return sum
    }
}
