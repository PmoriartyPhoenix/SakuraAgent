import Foundation

/// Renders an `EquationNode` tree three different ways, each for a different
/// audience:
/// - `latex(_:)` — fed to SwiftMath's `MTMathUILabel` for the pad's live
///   preview. Empty slots render as `\square` so an in-progress structural
///   template (e.g. a tapped fraction key with nothing drawn yet) still
///   shows its shape.
/// - `displayText(_:)` — a Unicode rendering for the candidate bar and as a
///   fallback where SwiftMath can't render (long division has no `\longdiv`
///   macro; `EquationPadWindowView` draws that case with `LongDivisionView`
///   instead). Also what `EquationTextPrettifier` targets when turning a
///   chat bubble's plain text back into Unicode for display.
/// - `llmText(_:)` — the plain, parseable form actually written into the
///   chat draft on Insert, matching the style `MathExpressionExtraction`
///   already expects (`"2*x + 3 = 11"`, `"sqrt(144)"`) so the local model,
///   `PythonMathSolver`, and the sympy pipeline all read it the same way
///   typed math would parse.
nonisolated enum EquationTextSerializer {
    // MARK: - LaTeX (preview)

    static func latex(_ node: EquationNode) -> String {
        switch node {
        case .empty:
            return "\\square"
        case .row(let items):
            return items.map(latex).joined(separator: " ")
        case .literal(let symbol):
            return latexLiteral(symbol)
        case .superscript(let base, let exponent):
            return "{\(latex(base))}^{\(latex(exponent))}"
        case .subscriptNode(let base, let index):
            return "{\(latex(base))}_{\(latex(index))}"
        case .fraction(let numerator, let denominator):
            return "\\frac{\(latex(numerator))}{\(latex(denominator))}"
        case .radical(let radicand):
            return "\\sqrt{\(latex(radicand))}"
        case .integral(let kind, let lower, let upper, let integrand):
            let command = integralCommand(for: kind)
            var bounds = ""
            if let lower { bounds += "_{\(latex(lower))}" }
            if let upper { bounds += "^{\(latex(upper))}" }
            return "\(command)\(bounds) \(latex(integrand))"
        case .derivative(let variable, let expression, let order):
            let power = order > 1 ? "^{\(order)}" : ""
            return "\\frac{d\(power)}{d\(variable)\(power)} \(latex(expression))"
        case .partialDerivative(let variable, let expression):
            return "\\frac{\\partial}{\\partial \(variable)} \(latex(expression))"
        case .limit(let variable, let target, let expression):
            return "\\lim_{\(variable) \\to \(latex(target))} \(latex(expression))"
        case .sum(let variable, let lower, let upper, let expression):
            return "\\sum_{\(variable)=\(latex(lower))}^{\(latex(upper))} \(latex(expression))"
        case .product(let variable, let lower, let upper, let expression):
            return "\\prod_{\(variable)=\(latex(lower))}^{\(latex(upper))} \(latex(expression))"
        case .longDivision(let divisor, let dividend):
            // SwiftMath has no long-division macro; this is only used if a
            // caller renders LaTeX before checking for this case specially
            // (see `EquationPadWindowView`, which prefers `LongDivisionView`).
            return "\(latex(divisor)) \\overline{\\smash{)}\(latex(dividend))}"
        }
    }

    private static func integralCommand(for kind: EquationNode.IntegralKind) -> String {
        switch kind {
        case .single: return "\\int"
        case .double: return "\\iint"
        case .contour: return "\\oint"
        }
    }

    private static let latexLiteralTable: [String: String] = [
        "×": "\\times", "·": "\\cdot", "÷": "\\div", "−": "-",
        "≤": "\\leq", "≥": "\\geq", "≠": "\\neq", "≈": "\\approx", "±": "\\pm",
        "π": "\\pi", "θ": "\\theta", "∞": "\\infty", "Δ": "\\Delta",
        "→": "\\to", "°": "^{\\circ}", "′": "'",
    ]

    private static func latexLiteral(_ symbol: String) -> String {
        latexLiteralTable[symbol] ?? symbol
    }

    // MARK: - Display text (Unicode)

    static func displayText(_ node: EquationNode) -> String {
        switch node {
        case .empty:
            return "▢"
        case .row(let items):
            return joinDisplay(items.map(displayText))
        case .literal(let symbol):
            return symbol
        case .superscript(let base, let exponent):
            return displayText(base) + unicodeSuperscript(displayText(exponent))
        case .subscriptNode(let base, let index):
            return displayText(base) + unicodeSubscript(displayText(index))
        case .fraction(let numerator, let denominator):
            return "(\(displayText(numerator)))/(\(displayText(denominator)))"
        case .radical(let radicand):
            return "√(\(displayText(radicand)))"
        case .integral(let kind, let lower, let upper, let integrand):
            let symbol = integralSymbol(for: kind)
            var bounds = ""
            if let lower, let upper {
                bounds = unicodeSubscript(displayText(lower)) + unicodeSuperscript(displayText(upper))
            } else if let lower {
                bounds = "_(\(displayText(lower)))"
            } else if let upper {
                bounds = "^(\(displayText(upper)))"
            }
            return "\(symbol)\(bounds) \(displayText(integrand))"
        case .derivative(let variable, let expression, let order):
            let mark = String(repeating: "′", count: max(order - 1, 0))
            return order > 1
                ? "d\(mark)/d\(variable)\(mark) \(displayText(expression))"
                : "d/d\(variable) \(displayText(expression))"
        case .partialDerivative(let variable, let expression):
            return "∂/∂\(variable) \(displayText(expression))"
        case .limit(let variable, let target, let expression):
            return "lim \(variable)→\(displayText(target)) \(displayText(expression))"
        case .sum(let variable, let lower, let upper, let expression):
            return "Σ \(variable)=\(displayText(lower))..\(displayText(upper)) \(displayText(expression))"
        case .product(let variable, let lower, let upper, let expression):
            return "Π \(variable)=\(displayText(lower))..\(displayText(upper)) \(displayText(expression))"
        case .longDivision(let divisor, let dividend):
            return "\(displayText(divisor))⟌\(displayText(dividend))"
        }
    }

    private static func integralSymbol(for kind: EquationNode.IntegralKind) -> String {
        switch kind {
        case .single: return "∫"
        case .double: return "∬"
        case .contour: return "∮"
        }
    }

    private static let superscriptDigits: [Character: Character] = [
        "0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴",
        "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹",
        "+": "⁺", "-": "⁻", "n": "ⁿ", "i": "ⁱ",
    ]
    private static let subscriptDigits: [Character: Character] = [
        "0": "₀", "1": "₁", "2": "₂", "3": "₃", "4": "₄",
        "5": "₅", "6": "₆", "7": "₇", "8": "₈", "9": "₉",
        "+": "₊", "-": "₋", "a": "ₐ", "e": "ₑ", "o": "ₒ", "x": "ₓ",
        "h": "ₕ", "k": "ₖ", "l": "ₗ", "m": "ₘ", "n": "ₙ", "p": "ₚ", "s": "ₛ", "t": "ₜ",
    ]

    /// Uses `MathExpressionBeautifier`'s own digit table for the digit case
    /// so both call sites agree on which glyphs look like, then extends it
    /// with the handful of non-digit superscripts (`n`, `i`, signs) this
    /// serializer additionally needs. Falls back to `^(…)` the moment any
    /// character in `text` has no Unicode superscript form. Not `private`:
    /// `EquationTextPrettifier` reuses it so a LaTeX/plain-text reply's
    /// bounds are superscripted exactly the way this serializer's own
    /// `displayText(_:)` would, keeping the two in lockstep by construction
    /// rather than by two independently-maintained tables.
    static func unicodeSuperscript(_ text: String) -> String {
        var result = ""
        for character in text {
            if let digit = MathExpressionBeautifier.superscriptDigit(character) {
                result.append(digit)
            } else if let mapped = superscriptDigits[character] {
                result.append(mapped)
            } else {
                return "^(\(text))"
            }
        }
        return result
    }

    static func unicodeSubscript(_ text: String) -> String {
        var result = ""
        for character in text {
            if let mapped = subscriptDigits[character] {
                result.append(mapped)
            } else {
                return "_(\(text))"
            }
        }
        return result
    }

    /// Both the Unicode display forms *and* their `llmLiteral`-translated
    /// equivalents (`*` for `×`, `<=` for `≤`, …) — `join` below is shared by
    /// `joinDisplay` and `joinLLM`, and an llm-form token like `"*"` needs
    /// the same spacing its display form `"×"` gets.
    private static let binaryOperators: Set<String> = [
        "+", "−", "-", "×", "÷", "·", "=", "≠", "≈", "<", ">", "≤", "≥", "±", "→",
        "*", "/", "<=", ">=", "!=", "->", "+/-", "approximately equals",
    ]

    /// Always gets a leading space when it follows something else, even
    /// though it isn't a binary operator — the differential `d` in `x² dx`
    /// reads badly glued to the integrand as `x²dx`. `d` is also one of this
    /// pad's plain single-letter variables, so this is a readability
    /// convention, not a disambiguation: `2 d` instead of `2d` for the rare
    /// case `d` is meant as a bare variable is an acceptable trade for
    /// integrals and derivatives reading correctly, which are far more
    /// common on this pad.
    private static let leftPadTokens: Set<String> = ["d"]

    private static func joinDisplay(_ tokens: [String]) -> String {
        join(tokens, operatorSpacing: true)
    }

    private static func join(_ tokens: [String], operatorSpacing: Bool) -> String {
        guard !tokens.isEmpty else { return "" }
        var result = tokens[0]
        for token in tokens.dropFirst() {
            let needsSpace = operatorSpacing
                && (binaryOperators.contains(token)
                    || binaryOperators.contains(where: { !$0.isEmpty && result.hasSuffix($0) })
                    || leftPadTokens.contains(token))
            result += needsSpace ? " \(token)" : token
        }
        return result
    }

    // MARK: - LLM text (what gets inserted)

    static func llmText(_ node: EquationNode) -> String {
        switch node {
        case .empty:
            return ""
        case .row(let items):
            return joinLLM(items.map(llmText))
        case .literal(let symbol):
            return llmLiteral(symbol)
        case .superscript(let base, let exponent):
            return "\(llmText(base))^\(llmParenthesizedIfNeeded(exponent))"
        case .subscriptNode(let base, let index):
            return "\(llmText(base))_\(llmParenthesizedIfNeeded(index))"
        case .fraction(let numerator, let denominator):
            return "(\(llmText(numerator)))/(\(llmText(denominator)))"
        case .radical(let radicand):
            return "sqrt(\(llmText(radicand)))"
        case .integral(let kind, let lower, let upper, let integrand):
            let name = integralName(for: kind)
            if let lower, let upper {
                return "\(name) from \(llmText(lower)) to \(llmText(upper)) of \(llmText(integrand))"
            }
            return "\(name) of \(llmText(integrand))"
        case .derivative(let variable, let expression, let order):
            let ordinal = Self.ordinal(order)
            return "\(ordinal)derivative with respect to \(variable) of \(llmText(expression))"
        case .partialDerivative(let variable, let expression):
            return "partial derivative with respect to \(variable) of \(llmText(expression))"
        case .limit(let variable, let target, let expression):
            return "limit as \(variable) -> \(llmText(target)) of \(llmText(expression))"
        case .sum(let variable, let lower, let upper, let expression):
            return "sum from \(variable) = \(llmText(lower)) to \(llmText(upper)) of \(llmText(expression))"
        case .product(let variable, let lower, let upper, let expression):
            return "product from \(variable) = \(llmText(lower)) to \(llmText(upper)) of \(llmText(expression))"
        case .longDivision(let divisor, let dividend):
            let dividendText = llmText(dividend)
            let divisorText = llmText(divisor)
            // "x"/"X" drawn or tapped as one of the digits (it's already a
            // plain drawable/typable letter — see `MathSymbolTemplates`)
            // means this is a missing-digit puzzle, not an ordinary division
            // problem: the LLM form says so explicitly, rather than leaving
            // it to guess what a bare "1X4 / X2" means.
            guard containsPlaceholderDigit(dividendText) || containsPlaceholderDigit(divisorText) else {
                return "long division: \(dividendText) / \(divisorText)"
            }
            return "long division with one or more digits replaced by X — figure out what digit each X stands for: dividend \(dividendText), divisor \(divisorText)"
        }
    }

    private static func containsPlaceholderDigit(_ text: String) -> Bool {
        text.lowercased().contains("x")
    }

    private static func integralName(for kind: EquationNode.IntegralKind) -> String {
        switch kind {
        case .single: return "integral"
        case .double: return "double integral"
        case .contour: return "contour integral"
        }
    }

    /// `1` → `""`, `2` → `"second "`, `3` → `"third "`, else `"order N "`.
    private static func ordinal(_ order: Int) -> String {
        switch order {
        case ...1: return ""
        case 2: return "second "
        case 3: return "third "
        case 4: return "fourth "
        default: return "order \(order) "
        }
    }

    private static func llmParenthesizedIfNeeded(_ node: EquationNode) -> String {
        let text = llmText(node)
        if case .literal = node { return text }
        return "(\(text))"
    }

    private static let llmLiteralTable: [String: String] = [
        "×": "*", "·": "*", "÷": "/", "−": "-",
        "≤": "<=", "≥": ">=", "≠": "!=", "≈": "approximately equals", "±": "+/-",
        "π": "pi", "θ": "theta", "∞": "infinity", "Δ": "delta",
        "→": "->", "°": " degrees", "′": "'",
        // `lim`/`Σ`/`Π`/`∂` are only ever emitted bare (`EquationLayoutParser`
        // has no spatial rule splitting out their bound/target/expression —
        // see its header comment), so this is a best-effort fallback rather
        // than the full "sum from … to … of …" phrasing `.sum`/`.product`/
        // `.limit` nodes get when a keypad key *does* build one of those
        // (`d/dx`, the one anchor the parser does recognize, builds a real
        // `.derivative` node and never reaches this table at all).
        "lim": "limit", "Σ": "sum of", "Π": "product of", "∂": "partial derivative of",
    ]

    private static func llmLiteral(_ symbol: String) -> String {
        llmLiteralTable[symbol] ?? symbol
    }

    private static func joinLLM(_ tokens: [String]) -> String {
        join(tokens, operatorSpacing: true)
    }
}
