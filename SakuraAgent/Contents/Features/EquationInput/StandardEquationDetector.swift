import Foundation

/// A problem put up in the Equation Pad: typeset at the top, with a graph or
/// a geometry picture when it is a standard equation. Never carries an answer.
nonisolated struct ShownProblem: Equatable, Sendable {
    /// Plain math as the solver reads it, e.g. "y = x^2 - 4".
    let plainText: String
    /// Plot it as soon as the pad opens (a function of x).
    let plotsAutomatically: Bool
    /// The picture for a standard geometry formula, when it is one.
    let figure: GeometryFigure?

    init(plainText: String, plotsAutomatically: Bool = false, figure: GeometryFigure? = nil) {
        self.plainText = plainText
        self.plotsAutomatically = plotsAutomatically
        self.figure = figure
    }

    var latex: String { PlainMathLatex.latex(from: plainText) }
}

/// Finds a standard equation inside a chat message — "plot y = x^2 - 4",
/// "what is a^2 + b^2 = c^2?", "C = 2πr" — so the app can open the Equation
/// Pad with it typeset and drawn. Conservative on purpose: only a function of
/// x written as y = …, or a textbook geometry formula, so ordinary
/// homework like "2x + 3 = 11" is left alone.
nonisolated enum StandardEquationDetector {
    static func detect(in message: String) -> ShownProblem? {
        if let function = functionOfX(in: message) { return function }
        if let geometry = geometryFormula(in: message) { return geometry }
        if GeometryFigureRecognizer.mentionsPythagoreanTheorem(message) {
            return ShownProblem(plainText: "a^2 + b^2 = c^2", figure: GeometryFigureRecognizer.genericPythagorean)
        }
        return nil
    }

    // MARK: - y = f(x)

    private static let functionPattern: NSRegularExpression? = {
        let rightSide = "(?:[0-9x\\s.+\\-*/^()²³π√×÷·−]|sin|cos|tan|sqrt|log|ln|exp|abs|pi)+"
        return try? NSRegularExpression(pattern: "(?:^|[\\s:,(])((?:y|f\\(x\\))\\s*=\\s*\(rightSide))")
    }()

    private static func functionOfX(in message: String) -> ShownProblem? {
        guard let regex = functionPattern else { return nil }
        let range = NSRange(message.startIndex..., in: message)
        for match in regex.matches(in: message, range: range) {
            guard let swiftRange = Range(match.range(at: 1), in: message) else { continue }
            let candidate = String(message[swiftRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let (left, right) = split(candidate), isUsableFunction(right) else { continue }
            return ShownProblem(plainText: "\(left) = \(right)", plotsAutomatically: true)
        }
        return nil
    }

    private static func split(_ equation: String) -> (String, String)? {
        let parts = equation.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, !parts[1].isEmpty else { return nil }
        return (parts[0], parts[1])
    }

    /// Needs an x, balanced brackets, and not a dangling operator.
    private static func isUsableFunction(_ rightSide: String) -> Bool {
        guard rightSide.contains("x"), let last = rightSide.last, !"+-*/^(".contains(last) else { return false }
        var depth = 0
        for character in rightSide {
            if character == "(" { depth += 1 }
            if character == ")" { depth -= 1 }
            if depth < 0 { return false }
        }
        return depth == 0
    }

    // MARK: - Geometry formulas

    private static func geometryFormula(in message: String) -> ShownProblem? {
        let separators = CharacterSet(charactersIn: "\n?!;")
        for unit in message.components(separatedBy: separators) where unit.contains("=") {
            let tokens = unit.split(whereSeparator: \.isWhitespace).map(String.init)
            guard tokens.count <= 14 else { continue }
            // Try every run of words, so "what is a^2 + b^2 = c^2 for?" still finds the formula.
            for start in tokens.indices {
                for end in stride(from: tokens.count, to: start, by: -1) {
                    let window = tokens[start..<end].joined(separator: " ")
                    guard window.contains("="), let figure = GeometryFigureRecognizer.recognize(window) else { continue }
                    return ShownProblem(plainText: window.trimmingCharacters(in: CharacterSet(charactersIn: ".,:")), figure: figure)
                }
            }
        }
        return nil
    }
}
