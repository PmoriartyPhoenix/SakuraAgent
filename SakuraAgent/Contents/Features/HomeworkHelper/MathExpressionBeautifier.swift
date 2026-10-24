import Foundation

/// Turns a plain parseable math expression (e.g. `"2*x + 3 = 11"`,
/// `"sqrt(144)"`, `"x^2"`) into a Unicode-typeset display string for the
/// "Check my answer" popup — real multiplication/division signs,
/// superscript exponents, and a radical sign for square roots — without
/// needing a LaTeX rendering package (none of this project's existing
/// dependencies ship one, and adding a new package requires the user's
/// own action in Xcode, not something this code can do unilaterally; see
/// `Docs/Decisions/Phase12-Ensemble-Verification.md`). Deliberately a
/// light text transform, not a typesetting engine — division specifically
/// is drawn properly by `LongDivisionView` instead, since the bracket
/// notation isn't representable as Unicode text at all.
nonisolated enum MathExpressionBeautifier {
    private static let superscriptDigits: [Character: Character] = [
        "0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴",
        "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹",
    ]

    /// Exposes a single entry of `superscriptDigits` so other math-text
    /// transforms (`MathNotationConverter`) can reuse the same table instead
    /// of duplicating it.
    static func superscriptDigit(_ digit: Character) -> Character? {
        superscriptDigits[digit]
    }

    static func beautify(_ expression: String) -> String {
        var result = replaceSqrt(expression)
        result = result.replacingOccurrences(of: "*", with: "×")
        result = result.replacingOccurrences(of: "/", with: "÷")
        result = replaceExponents(result)
        return result
    }

    /// `sqrt(144)` → `√144`; `sqrt(x+1)` → `√(x+1)` (parens kept when the
    /// argument isn't a single token, since `√x+1` would misleadingly read
    /// as `(√x) + 1`). Not `private`: `EquationTextPrettifier` reuses it
    /// directly for the same reason `superscriptDigit` is exposed above —
    /// one canonical sqrt-to-radical transform instead of two.
    static func replaceSqrt(_ text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"sqrt\(([^()]+)\)"#) else { return text }
        let nsText = text as NSString
        var result = text
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        for match in matches.reversed() {
            guard let argRange = Range(match.range(at: 1), in: text), let fullRange = Range(match.range, in: text) else { continue }
            let argument = String(text[argRange])
            let isSingleToken = argument.allSatisfy { $0.isNumber || $0.isLetter || $0 == "." }
            let replacement = isSingleToken ? "√\(argument)" : "√(\(argument))"
            result.replaceSubrange(fullRange, with: replacement)
        }
        return result
    }

    /// `x^2` → `x²`; falls back to leaving `^N` as-is when `N` has a digit
    /// this table doesn't cover (none do, 0-9 is complete) or isn't purely
    /// numeric (e.g. `x^(n+1)`, which has no single-glyph superscript).
    private static func replaceExponents(_ text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"\^(\d+)"#) else { return text }
        let nsText = text as NSString
        var result = text
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        for match in matches.reversed() {
            guard let digitsRange = Range(match.range(at: 1), in: text), let fullRange = Range(match.range, in: text) else { continue }
            let digits = text[digitsRange]
            let superscripted = String(digits.compactMap { superscriptDigits[$0] })
            guard superscripted.count == digits.count else { continue }
            result.replaceSubrange(fullRange, with: superscripted)
        }
        return result
    }
}
