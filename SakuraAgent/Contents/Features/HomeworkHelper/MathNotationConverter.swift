import Foundation

/// Converts plain-text math phrasing (e.g. "take the limit of f(x) x2 + 2x")
/// into Unicode math notation ("lim f(x) x² + 2x") — the same light
/// text-transform philosophy as `MathExpressionBeautifier` (no LaTeX
/// rendering package among this project's dependencies), extended to cover
/// natural-language phrasing rather than just already-parseable expressions
/// like `x^2`.
nonisolated enum MathNotationConverter {
    static func convert(_ text: String) -> String {
        let (protectedText, derivatives) = protectDerivativeNotation(text)
        var result = protectedText
        result = replaceLimitPhrase(result)
        result = replaceLimitTarget(result)
        result = replaceWordOperators(result)
        result = MathExpressionBeautifier.beautify(result)
        result = replaceImplicitExponents(result)
        for (placeholder, original) in derivatives {
            result = result.replacingOccurrences(of: placeholder, with: original)
        }
        return result
    }

    /// Leibniz derivative notation (`dy/dx`, `df/dx`) uses the same `/` that
    /// `MathExpressionBeautifier.beautify` otherwise turns into `÷` for
    /// ordinary division — swapping it there would corrupt `dy/dx` into
    /// `dy÷dx`. Each match is swapped out for a placeholder before the rest
    /// of `convert` runs and restored verbatim afterward.
    ///
    /// The placeholder word itself ("DERIV", 5 letters) is deliberately
    /// longer than 2 letters so `replaceImplicitExponents` can never treat
    /// its own trailing index digit as an exponent to superscript — same
    /// word-boundary reasoning that keeps that pattern from matching
    /// `gpt4`/`web3` (see its doc comment). A shorter placeholder like
    /// `"§D2§"` would collide: `D` + `2` alone satisfies the 1-2-letter
    /// exponent shape, and once superscripted the literal lookup below would
    /// no longer find it to restore.
    private static func protectDerivativeNotation(_ text: String) -> (String, [String: String]) {
        guard let regex = try? NSRegularExpression(pattern: #"\bd[a-zA-Z]/d[a-zA-Z]\b"#) else { return (text, [:]) }
        let nsText = text as NSString
        var result = text
        var placeholders: [String: String] = [:]
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        for (index, match) in matches.enumerated().reversed() {
            guard let fullRange = Range(match.range, in: text) else { continue }
            let placeholder = "§DERIV\(index)§"
            placeholders[placeholder] = String(text[fullRange])
            result.replaceSubrange(fullRange, with: placeholder)
        }
        return (result, placeholders)
    }

    /// "take the limit of" / "find the limit of" / "the limit of" / "limit of" → "lim".
    private static func replaceLimitPhrase(_ text: String) -> String {
        replacing(text, pattern: #"(?i)\b(?:take |find )?the limit of\b|\blimit of\b"#, with: "lim")
    }

    /// "as x approaches 0" / "as x -> 0" / "as x tends to 0" → "(x → 0)".
    private static func replaceLimitTarget(_ text: String) -> String {
        replacing(
            text,
            pattern: #"(?i)\bas\s+([a-zA-Z])\s+(?:approaches|tends to|goes to|->|→)\s+([^\s,.;]+)"#,
            with: "($1 → $2)"
        )
    }

    /// "x squared" → "x²"; "x cubed" → "x³"; "times" → "×"; "divided by 2" /
    /// "divided 2" (the "by" is optional — "2 divided 20040" parses the
    /// same as "2 divided by 20040") → "÷". Requires a digit immediately
    /// after so an unrelated sentence like "the class was divided into
    /// groups" is never touched.
    private static func replaceWordOperators(_ text: String) -> String {
        var result = replacing(text, pattern: #"(?i)\b(\w+)\s+squared\b"#, with: "$1²")
        result = replacing(result, pattern: #"(?i)\b(\w+)\s+cubed\b"#, with: "$1³")
        result = replacing(result, pattern: #"(?i)\btimes\b"#, with: "×")
        result = replacing(result, pattern: #"(?i)\bdivided\s+(?:by\s+)?(?=\d)"#, with: "÷ ")
        return result
    }

    /// `x2` → `x²`, and `2x2` → `2x²` (a leading coefficient digit run is
    /// kept as-is) — a short (1-2 letter) variable immediately followed by
    /// a single digit 2-9. The leading digit run is optional specifically
    /// so a bare coefficient+letter with no trailing digit (`2x`) still
    /// falls through unmatched, since there's nothing for the mandatory
    /// `[2-9]` group to consume.
    ///
    /// Anchored on a zero-width "start of string or just past a non-
    /// alphanumeric character" lookbehind rather than `\b` on the *letter*
    /// run specifically, because `\b` never fires between a digit and a
    /// letter (both count as word characters) — `2x2` is one contiguous
    /// run with no internal boundary, so a `\b`-before-the-letters version
    /// could never reach the `x2` inside it. Still excludes longer
    /// alphanumeric tokens (`gpt4`, `covid19`, `web3`): those need more
    /// than 2 letters or more than 1 digit to spell, which no longer fits
    /// between the start-anchor and the trailing `\b`.
    private static func replaceImplicitExponents(_ text: String) -> String {
        guard let regex = try? NSRegularExpression(
            pattern: #"(?:^|(?<=[^a-zA-Z0-9]))(\d*)([a-zA-Z]{1,2})([2-9])\b"#
        ) else { return text }
        let nsText = text as NSString
        var result = text
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        for match in matches.reversed() {
            guard let digitsRange = Range(match.range(at: 1), in: text),
                  let letterRange = Range(match.range(at: 2), in: text),
                  let expDigitRange = Range(match.range(at: 3), in: text),
                  let fullRange = Range(match.range, in: text),
                  let expDigit = text[expDigitRange].first,
                  let superscripted = MathExpressionBeautifier.superscriptDigit(expDigit)
            else { continue }
            result.replaceSubrange(fullRange, with: "\(text[digitsRange])\(text[letterRange])\(superscripted)")
        }
        return result
    }

    private static func replacing(_ text: String, pattern: String, with template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let range = NSRange(location: 0, length: (text as NSString).length)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: template)
    }
}
