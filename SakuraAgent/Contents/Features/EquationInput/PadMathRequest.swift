import Foundation

/// What a pad button asks the math solver to do with the written equation.
nonisolated enum PadOperation: String, CaseIterable, Sendable {
    case solve, expand, factor, simplify, derivative, integral, limit, graph

    var title: String {
        switch self {
        case .solve: String(localized: "Solve")
        case .expand: String(localized: "Expand")
        case .factor: String(localized: "Factor")
        case .simplify: String(localized: "Simplify")
        case .derivative: String(localized: "Derivative")
        case .integral: String(localized: "Integral")
        case .limit: String(localized: "Limit")
        case .graph: String(localized: "Graph")
        }
    }

    /// Everything except the graph hands over an answer, so Homework Helper
    /// (which teaches the steps instead) switches these off.
    var givesAnAnswer: Bool { self != .graph }
}

nonisolated struct SolverRequest: Equatable, Sendable {
    let kind: String
    let expression: String
    let variable: String
}

nonisolated enum PadMathError: Error, Equatable, Sendable {
    case nothingWritten
    case needsEquals
    case expectsExpression
    case noVariable
    case badRange

    var message: String {
        switch self {
        case .nothingWritten: String(localized: "Write or draw something first.")
        case .needsEquals: String(localized: "Add an = to solve for the letter.")
        case .expectsExpression: String(localized: "This needs an expression, not an equation.")
        case .noVariable: String(localized: "There is no letter to work with.")
        case .badRange: String(localized: "The graph range needs a smaller number first, then a bigger one.")
        }
    }
}

/// Turns the pad's plain text into a solver request. Pure, so each button's
/// reading of "what do you mean by this equation" is testable.
nonisolated enum PadMathRequest {
    static func build(
        _ operation: PadOperation,
        text: String,
        limitPoint: String = "0",
        plotRange: ClosedRange<Double> = -10...10
    ) -> Result<SolverRequest, PadMathError> {
        var plain = PlainMathLatex.normalize(text).trimmingCharacters(in: .whitespacesAndNewlines)
        // "2 + 3 =" is just the sum, waiting for its answer.
        while plain.hasSuffix("=") { plain = String(plain.dropLast()).trimmingCharacters(in: .whitespaces) }
        guard !plain.isEmpty else { return .failure(.nothingWritten) }

        let sides = plain.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        let hasEquals = sides.count == 2
        let isFunctionForm = hasEquals && ["y", "f(x)"].contains(sides[0].replacingOccurrences(of: " ", with: ""))
        // "y = x^2 - 4" is a function; its right side is the expression to work on.
        let expression = isFunctionForm ? sides[1] : plain
        let letters = variables(in: expression)

        switch operation {
        case .solve:
            if isFunctionForm {
                // Where does the function cross zero?
                guard let variable = preferredVariable(letters) else { return .failure(.noVariable) }
                return .success(SolverRequest(kind: "equation", expression: "\(expression) = 0", variable: variable))
            }
            if hasEquals {
                guard let variable = preferredVariable(variables(in: plain)) else {
                    return .success(SolverRequest(kind: "arithmetic", expression: sides[0], variable: ""))
                }
                return .success(SolverRequest(kind: "equation", expression: plain, variable: variable))
            }
            guard letters.isEmpty else { return .failure(.needsEquals) }
            return .success(SolverRequest(kind: "arithmetic", expression: plain, variable: ""))

        case .expand, .factor, .simplify:
            guard isFunctionForm || !hasEquals else { return .failure(.expectsExpression) }
            return .success(SolverRequest(kind: operation.rawValue, expression: expression, variable: ""))

        case .derivative, .integral:
            guard isFunctionForm || !hasEquals else { return .failure(.expectsExpression) }
            guard let variable = preferredVariable(letters) else { return .failure(.noVariable) }
            return .success(SolverRequest(kind: operation.rawValue, expression: expression, variable: variable))

        case .limit:
            guard isFunctionForm || !hasEquals else { return .failure(.expectsExpression) }
            guard let variable = preferredVariable(letters) else { return .failure(.noVariable) }
            let point = limitPoint.trimmingCharacters(in: .whitespaces)
                .replacingOccurrences(of: "∞", with: "oo")
                .replacingOccurrences(of: "infinity", with: "oo")
            return .success(SolverRequest(kind: "limit", expression: expression, variable: "\(variable)->\(point.isEmpty ? "0" : point)"))

        case .graph:
            guard isFunctionForm || !hasEquals else { return .failure(.expectsExpression) }
            guard let variable = preferredVariable(letters) else { return .failure(.noVariable) }
            guard plotRange.lowerBound < plotRange.upperBound else { return .failure(.badRange) }
            return .success(SolverRequest(kind: "plot", expression: expression, variable: "\(variable),\(plotRange.lowerBound),\(plotRange.upperBound)"))
        }
    }

    /// The single letters used as unknowns, ignoring function names and pi.
    static func variables(in plain: String) -> [String] {
        let withoutNames = plain.replacingOccurrences(
            of: "\\b(sin|cos|tan|cot|sec|csc|asin|acos|atan|sqrt|log|ln|exp|abs|pi)\\b",
            with: " ",
            options: .regularExpression
        )
        var seen: [String] = []
        for character in withoutNames where character.isLetter {
            let letter = String(character)
            if !seen.contains(letter) { seen.append(letter) }
        }
        return seen
    }

    private static func preferredVariable(_ letters: [String]) -> String? {
        letters.contains("x") ? "x" : letters.first
    }
}
