import Foundation

/// Flags chat input that reads like a plain-text math expression worth
/// offering to convert into Unicode math notation via
/// `MathNotationConverter` — e.g. "take the limit of f(x) x2 + 2x". Mirrors
/// `HomeworkAnswerPatternDetector`'s banner-driven design: `ChatView` has no
/// pre-send hook, so detection only ever offers a suggestion while the user
/// is still typing, never intercepts the actual send.
nonisolated enum MathNotationDetector {
    /// A short (1-2 letter) variable immediately followed by a single digit
    /// 2-9, e.g. `x2`, `f2`, `t3` — the implicit-exponent shorthand
    /// `MathNotationConverter` turns into a superscript.
    private static let implicitExponentPattern = try? NSRegularExpression(pattern: #"\b[a-zA-Z]{1,2}[2-9]\b"#)

    /// Single-letter function-call notation, e.g. `f(x)`, `g(t)`.
    private static let functionNotationPattern = try? NSRegularExpression(pattern: #"\b[a-zA-Z]\([a-zA-Z]\)"#)

    private static let explicitExponentPattern = try? NSRegularExpression(pattern: #"\^\d"#)

    /// "divided by 2" / "divided 20040" — the "by" is optional, but a digit
    /// must follow so an unrelated sentence like "the class was divided
    /// into groups" never matches.
    private static let dividedPattern = try? NSRegularExpression(pattern: #"(?i)\bdivided\s+(?:by\s+)?\d"#)

    /// Leibniz derivative notation, e.g. `dy/dx`, `df/dx`.
    private static let derivativePattern = try? NSRegularExpression(pattern: #"\bd[a-zA-Z]/d[a-zA-Z]\b"#)

    static func detects(_ text: String) -> Bool {
        guard !text.isEmpty else { return false }
        let lowercased = text.lowercased()
        if lowercased.contains("sqrt(") { return true }
        if lowercased.contains("limit of") { return true }
        if lowercased.contains("squared") || lowercased.contains("cubed") { return true }
        if matches(explicitExponentPattern, in: text) { return true }
        if matches(implicitExponentPattern, in: text) { return true }
        if matches(functionNotationPattern, in: text) { return true }
        if matches(dividedPattern, in: text) { return true }
        if matches(derivativePattern, in: text) { return true }
        return false
    }

    private static func matches(_ regex: NSRegularExpression?, in text: String) -> Bool {
        guard let regex else { return false }
        let range = NSRange(location: 0, length: (text as NSString).length)
        return regex.firstMatch(in: text, range: range) != nil
    }
}
