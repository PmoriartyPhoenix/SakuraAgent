import CoreGraphics
import Foundation

/// Hand-authored stroke shapes for every symbol `TrackpadDrawingView` can
/// recognize, turned into `PointCloudRecognizer.Template`s once at first use.
///
/// Authored on a 0...100 square with the same origin-top-left, y-down
/// convention `TrackpadDrawingView` normalizes its own captured points into
/// before handing them to `PointCloudRecognizer` — the absolute scale and
/// position never matter (every cloud is rescaled and recentered before
/// matching), only this shared axis orientation does, since a shape flipped
/// vertically is a different point cloud.
///
/// Not every symbol in the Equation Pad's table is here. A few are
/// impossible to tell apart by stroke shape alone once scale is normalized
/// away — `|` (absolute value) is geometrically identical to a single-stroke
/// `1`, and multi-letter words like `lim` aren't a single gesture at all —
/// so those are keypad-only (see `EquationKeypadView`), not drawable.
/// Visually similar survivors that *are* kept as templates (Σ vs Π vs π)
/// lean on the pad's candidate bar to let a person pick the right one rather
/// than trying to force shape-only disambiguation.
nonisolated enum MathSymbolTemplates {
    static let all: [PointCloudRecognizer.Template] = buildTemplates()

    private static func buildTemplates() -> [PointCloudRecognizer.Template] {
        rawStrokes.flatMap { symbol, variants in
            variants.map { PointCloudRecognizer.makeTemplate(symbol: symbol, strokes: $0) }
        }
    }

    /// Multiple stroke-sets per symbol cover common variant ways of drawing
    /// it (e.g. `×` crossed in either stroke order — harmless to list both
    /// since `PointCloudRecognizer` is already stroke-order invariant within
    /// one attempt, but not across which stroke a person draws *first* when
    /// that changes the resulting point distribution along the path).
    private static let rawStrokes: [(symbol: String, variants: [[[CGPoint]]])] = [
        // MARK: Digits
        ("0", [[circle(center: p(50, 50), radius: 38)]]),
        ("1", [[polyline([p(38, 22), p(50, 10), p(50, 90)])]]),
        ("2", [[polyline([p(25, 25), p(35, 10), p(65, 10), p(75, 25), p(68, 42), p(25, 85), p(80, 85)])]]),
        ("3", [[polyline([p(25, 15), p(65, 12), p(72, 30), p(48, 50), p(72, 58), p(68, 82), p(25, 88)])]]),
        ("4", [[polyline([p(58, 10), p(18, 65), p(82, 65)]), line(p(65, 40), p(65, 90))]]),
        ("5", [[polyline([p(72, 15), p(28, 15), p(25, 48), p(50, 40), p(70, 58), p(60, 82), p(28, 82)])]]),
        ("6", [[polyline([p(68, 15), p(38, 22), p(24, 55), p(30, 82), p(58, 85), p(70, 68), p(62, 50), p(35, 50)])]]),
        ("7", [[polyline([p(22, 15), p(78, 15), p(42, 88)])]]),
        ("8", [[circle(center: p(50, 32), radius: 17), circle(center: p(50, 68), radius: 19)]]),
        ("9", [[polyline([p(65, 52), p(38, 54), p(30, 35), p(42, 17), p(62, 18), p(70, 36), p(64, 56), p(42, 85)])]]),

        // MARK: Variables / Greek
        ("x", [[line(p(18, 15), p(82, 85)), line(p(82, 15), p(18, 85))]]),
        ("y", [[line(p(20, 15), p(50, 52)), line(p(80, 15), p(25, 90))]]),
        ("z", [[polyline([p(20, 15), p(80, 15), p(20, 85), p(80, 85)])]]),
        ("n", [[polyline([p(20, 85), p(20, 30), p(50, 14), p(80, 30), p(80, 85)])]]),
        ("a", [[polyline([p(68, 22), p(40, 15), p(25, 35), p(30, 60), p(55, 66), p(70, 46), p(70, 85)])]]),
        ("b", [[line(p(25, 10), p(25, 85)), circle(center: p(50, 62), radius: 18)]]),
        ("c", [[arc(center: p(50, 50), radius: 36, fromDegrees: 35, toDegrees: 325)]]),
        ("d", [[line(p(75, 10), p(75, 85)), circle(center: p(50, 62), radius: 18)]]),
        ("e", [[polyline([p(72, 45), p(30, 45), p(25, 65), p(42, 85), p(70, 78)])]]),
        ("f", [[polyline([p(56, 10), p(40, 10), p(34, 32), p(34, 85)]), line(p(18, 40), p(56, 40))]]),
        ("t", [[line(p(50, 10), p(50, 85)), line(p(25, 30), p(75, 30))]]),
        ("θ", [[circle(center: p(50, 50), radius: 34), line(p(18, 50), p(82, 50))]]),
        ("π", [[line(p(18, 25), p(82, 25)), line(p(35, 25), p(35, 85)), line(p(65, 25), p(65, 85))]]),

        // MARK: Arithmetic
        ("+", [[line(p(50, 14), p(50, 86)), line(p(14, 50), p(86, 50))]]),
        ("−", [[line(p(14, 50), p(86, 50))]]),
        ("×", [
            [line(p(14, 14), p(86, 86)), line(p(86, 14), p(14, 86))],
            [line(p(86, 14), p(14, 86)), line(p(14, 14), p(86, 86))],
        ]),
        ("·", [[circle(center: p(50, 50), radius: 5)]]),
        ("÷", [[line(p(14, 50), p(86, 50)), circle(center: p(50, 20), radius: 4), circle(center: p(50, 80), radius: 4)]]),
        ("=", [[line(p(14, 35), p(86, 35)), line(p(14, 65), p(86, 65))]]),
        ("≠", [[line(p(14, 35), p(86, 35)), line(p(14, 65), p(86, 65)), line(p(68, 12), p(22, 88))]]),
        ("≈", [[wave(y: 35), wave(y: 65)]]),
        ("<", [[polyline([p(72, 14), p(22, 50), p(72, 86)])]]),
        (">", [[polyline([p(28, 14), p(78, 50), p(28, 86)])]]),
        ("≤", [[polyline([p(72, 18), p(22, 44), p(72, 70)]), line(p(18, 86), p(82, 86))]]),
        ("≥", [[polyline([p(28, 18), p(78, 44), p(28, 70)]), line(p(18, 86), p(82, 86))]]),
        ("±", [[line(p(50, 12), p(50, 52)), line(p(14, 32), p(86, 32)), line(p(14, 74), p(86, 74))]]),
        ("(", [[arc(center: p(96, 50), radius: 48, fromDegrees: 130, toDegrees: 230)]]),
        (")", [[arc(center: p(4, 50), radius: 48, fromDegrees: -50, toDegrees: 50)]]),
        ("[", [[polyline([p(62, 14), p(30, 14), p(30, 86), p(62, 86)])]]),
        ("]", [[polyline([p(38, 14), p(70, 14), p(70, 86), p(38, 86)])]]),
        (",", [[line(p(50, 68), p(44, 90))]]),
        (".", [[circle(center: p(50, 85), radius: 4)]]),
        ("%", [[circle(center: p(28, 28), radius: 12), circle(center: p(72, 72), radius: 12), line(p(78, 14), p(14, 86))]]),

        // MARK: Algebra
        ("√", [[polyline([p(10, 55), p(24, 66), p(38, 28), p(56, 86), p(88, 12)])]]),

        // MARK: Long division
        ("⟌", [[arc(center: p(18, 52), radius: 40, fromDegrees: -65, toDegrees: 65), line(p(18, 10), p(92, 10))]]),

        // MARK: Calculus
        ("∫", [[polyline([p(70, 8), p(54, 14), p(34, 30), p(30, 50), p(34, 70), p(50, 86), p(64, 92)])]]),
        ("∬", [
            [polyline([p(58, 8), p(46, 13), p(30, 28), p(27, 46), p(30, 64), p(43, 78), p(53, 83)]),
             polyline([p(82, 8), p(70, 13), p(54, 28), p(51, 46), p(54, 64), p(67, 78), p(77, 83)])],
        ]),
        ("∮", [[polyline([p(70, 8), p(54, 14), p(34, 30), p(30, 50), p(34, 70), p(50, 86), p(64, 92)]), circle(center: p(50, 50), radius: 10)]]),
        ("∂", [[polyline([p(62, 14), p(38, 18), p(24, 42), p(30, 68), p(52, 80), p(66, 64), p(55, 48), p(32, 50)])]]),
        ("→", [[line(p(14, 50), p(76, 50)), polyline([p(54, 28), p(76, 50), p(54, 72)])]]),
        ("∞", [[lemniscate(center: p(50, 50), scale: 36)]]),
        ("Σ", [[polyline([p(72, 14), p(28, 14), p(54, 50), p(28, 86), p(72, 86)])]]),
        ("Π", [[line(p(14, 18), p(86, 18)), line(p(26, 18), p(26, 86)), line(p(74, 18), p(74, 86))]]),
        ("Δ", [[polyline([p(50, 12), p(88, 86), p(12, 86), p(50, 12)])]]),
        ("′", [[line(p(40, 18), p(56, 46))]]),

        // MARK: Misc
        ("°", [[circle(center: p(50, 28), radius: 11)]]),
        ("!", [[line(p(50, 12), p(50, 62)), circle(center: p(50, 80), radius: 4)]]),
    ]

    // MARK: - Point generators

    private static func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

    private static func line(_ a: CGPoint, _ b: CGPoint, steps: Int = 10) -> [CGPoint] {
        (0...steps).map { i in
            let t = CGFloat(i) / CGFloat(steps)
            return CGPoint(x: a.x + t * (b.x - a.x), y: a.y + t * (b.y - a.y))
        }
    }

    /// Connects consecutive points with straight segments, forming one
    /// continuous multi-point stroke (e.g. the zig-zag of a hand-drawn `2`).
    private static func polyline(_ points: [CGPoint], stepsPerSegment: Int = 8) -> [CGPoint] {
        guard points.count > 1 else { return points }
        var result: [CGPoint] = []
        for i in 0..<(points.count - 1) {
            result.append(contentsOf: line(points[i], points[i + 1], steps: stepsPerSegment).dropLast())
        }
        result.append(points[points.count - 1])
        return result
    }

    private static func arc(center: CGPoint, radius: CGFloat, fromDegrees: CGFloat, toDegrees: CGFloat, steps: Int = 20) -> [CGPoint] {
        (0...steps).map { i in
            let t = CGFloat(i) / CGFloat(steps)
            let angle = (fromDegrees + t * (toDegrees - fromDegrees)) * .pi / 180
            return CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
        }
    }

    private static func circle(center: CGPoint, radius: CGFloat, steps: Int = 24) -> [CGPoint] {
        arc(center: center, radius: radius, fromDegrees: 0, toDegrees: 360, steps: steps)
    }

    /// A short sideways sine ripple, for `≈`'s two tilde-like strokes.
    private static func wave(y: CGFloat, steps: Int = 16) -> [CGPoint] {
        (0...steps).map { i in
            let t = CGFloat(i) / CGFloat(steps)
            let x = 14 + t * 72
            return CGPoint(x: x, y: y + 9 * sin(t * .pi * 2))
        }
    }

    /// A Bernoulli lemniscate — a sideways figure-eight, drawn as one
    /// continuous stroke the way people actually draw `∞`.
    private static func lemniscate(center: CGPoint, scale: CGFloat, steps: Int = 32) -> [CGPoint] {
        (0...steps).map { i in
            let t = CGFloat(i) / CGFloat(steps) * 2 * .pi
            let denominator = 1 + sin(t) * sin(t)
            let x = scale * cos(t) / denominator
            let y = scale * sin(t) * cos(t) / denominator
            return CGPoint(x: center.x + x, y: center.y + y)
        }
    }
}
