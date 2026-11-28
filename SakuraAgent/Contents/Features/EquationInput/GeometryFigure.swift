import Foundation

/// A picture for a standard geometry formula, drawn by `GeometryFigureView`.
nonisolated enum GeometryFigure: Equatable, Sendable {
    /// a² + b² = c²: a right triangle with a square on each side. `legA`,
    /// `legB` and `hypotenuse` are the side labels; `areaA`, `areaB` and
    /// `areaC` label the squares (numbers when the sides are numbers).
    case pythagorean(legA: String, legB: String, hypotenuse: String, areaA: String, areaB: String, areaC: String, lengthA: Double, lengthB: Double)
    /// C = πd, C = 2πr or A = πr².
    case circle(CircleFormula, letter: String)
    /// A = l × w (or b × h).
    case rectangle(width: String, height: String)
    /// A = ½ b h.
    case triangle(base: String, height: String)
    /// A = s².
    case square(side: String)

    nonisolated enum CircleFormula: Equatable, Sendable {
        case circumferenceFromDiameter
        case circumferenceFromRadius
        case area
    }

    /// A one-line caption under the picture.
    var caption: String {
        switch self {
        case .pythagorean:
            String(localized: "The areas of the two smaller squares add up to the area of the biggest square.")
        case .circle(.circumferenceFromDiameter, _):
            String(localized: "The distance around a circle is π times the distance across it (the diameter).")
        case .circle(.circumferenceFromRadius, _):
            String(localized: "The distance around a circle is 2 × π × the radius.")
        case .circle(.area, _):
            String(localized: "The area of a circle is π times the radius times the radius.")
        case .rectangle:
            String(localized: "The area of a rectangle is its width times its height.")
        case .triangle:
            String(localized: "The area of a triangle is half of its base times its height.")
        case .square:
            String(localized: "The area of a square is its side times itself.")
        }
    }
}

/// Recognizes a standard geometry formula in plain math text. Pure and
/// literal: it only matches the textbook forms, so "x = ab" is never a shape.
nonisolated enum GeometryFigureRecognizer {
    static func recognize(_ text: String) -> GeometryFigure? {
        // "a^2 + b^2 = c^2" → "a^2+b^2=c^2"; products lose their stars and spaces.
        let compact = PlainMathLatex.normalize(text).lowercased()
            .filter { !$0.isWhitespace && $0 != "*" }
        if let figure = pythagorean(compact) { return figure }
        if let figure = circle(compact) { return figure }
        return flatShape(compact)
    }

    /// True for the words that name the theorem even with no formula.
    static func mentionsPythagoreanTheorem(_ text: String) -> Bool {
        let lowered = text.lowercased()
        return lowered.contains("pythagor") || lowered.contains("三平方")
    }

    static var genericPythagorean: GeometryFigure {
        .pythagorean(legA: "a", legB: "b", hypotenuse: "c", areaA: "a²", areaB: "b²", areaC: "c²", lengthA: 3, lengthB: 4)
    }

    // MARK: - Patterns

    private static let side = "([a-z]|[0-9]+(?:\\.[0-9]+)?)"

    private static func pythagorean(_ compact: String) -> GeometryFigure? {
        let sum = "\(side)\\^2\\+\(side)\\^2"
        if let groups = match("^\(sum)=\(side)\\^2$", in: compact) {
            return pythagoreanFigure(groups[0], groups[1], groups[2])
        }
        if let groups = match("^\(side)\\^2=\(sum)$", in: compact) {
            return pythagoreanFigure(groups[1], groups[2], groups[0])
        }
        return nil
    }

    private static func pythagoreanFigure(_ a: String, _ b: String, _ c: String) -> GeometryFigure {
        let lengthA = Double(a)
        let lengthB = Double(b)
        func area(_ label: String) -> String {
            guard let value = Double(label) else { return "\(label)²" }
            return format(value * value)
        }
        return .pythagorean(
            legA: a, legB: b, hypotenuse: c,
            areaA: area(a), areaB: area(b), areaC: area(c),
            lengthA: lengthA ?? 3, lengthB: lengthB ?? 4
        )
    }

    private static func circle(_ compact: String) -> GeometryFigure? {
        // C = πd
        if let groups = match("^([a-z])=pi([a-z])$", in: compact) {
            return .circle(.circumferenceFromDiameter, letter: groups[1])
        }
        // C = 2πr, or C = π · 2r
        if let groups = match("^([a-z])=2pi([a-z])$", in: compact) ?? match("^([a-z])=pi2([a-z])$", in: compact) {
            return .circle(.circumferenceFromRadius, letter: groups[1])
        }
        // A = πr², or A = r²π
        if let groups = match("^([a-z])=pi([a-z])\\^2$", in: compact) ?? match("^([a-z])=([a-z])\\^2pi$", in: compact) {
            return .circle(.area, letter: groups[1])
        }
        return nil
    }

    private static func flatShape(_ compact: String) -> GeometryFigure? {
        // Area of a rectangle: A = lw, A = bh
        if let groups = match("^a=([a-z])([a-z])$", in: compact), isRectanglePair(groups[0], groups[1]) {
            return .rectangle(width: groups[0], height: groups[1])
        }
        // Area of a triangle: A = 1/2bh, (1/2)bh, bh/2, (bh)/2
        if let groups = match("^a=\\(?1/2\\)?([a-z])([a-z])$", in: compact) ?? match("^a=\\(?([a-z])([a-z])\\)?/2$", in: compact),
           isRectanglePair(groups[0], groups[1]) {
            return .triangle(base: groups[0], height: groups[1])
        }
        // Area of a square: A = s²
        if let groups = match("^a=([a-z])\\^2$", in: compact), groups[0] != "a" {
            return .square(side: groups[0])
        }
        return nil
    }

    /// Only the usual letters for two sides, so "a = xy" isn't taken for a shape.
    private static func isRectanglePair(_ first: String, _ second: String) -> Bool {
        ["lw", "wl", "bh", "hb"].contains(first + second)
    }

    // MARK: - Helpers

    private static func match(_ pattern: String, in text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let result = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
        else { return nil }
        return (1..<result.numberOfRanges).compactMap { index in
            Range(result.range(at: index), in: text).map { String(text[$0]) }
        }
    }

    private static func format(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(value)
    }
}
