import Foundation
import ManifoldKit

/// Display-only inverse of `EquationTextSerializer.llmText(_:)`, used purely
/// to make chat bubbles easier to read — never applied to what's stored or
/// sent to the model. `MainChatWindowView` installs this via ManifoldKit's
/// `.chatMessageRenderer` seam to rewrite a message's text parts right
/// before they're handed to `MessageBubbleView`; the saved `ChatMessage` and
/// everything the model sees stay in plain text.
///
/// For a user bubble, this is rebuilt from the stored plain text every time
/// it draws (no separate "pretty" copy is ever persisted), so it still shows
/// Unicode after quitting and relaunching. For an assistant reply, the same
/// transform also converts LaTeX the model wrote on its own — this function
/// doesn't know or care whether a plain-text phrase came from
/// `EquationTextSerializer` or from the model choosing similar wording.
nonisolated enum EquationTextPrettifier {
    static func prettify(_ text: String, role: MessageRole) -> String {
        guard !text.isEmpty else { return text }
        let (masked, placeholders) = maskProtectedSpans(text)
        var result = masked
        result = convertLatexSpans(result)
        result = convertPhrases(result)
        result = convertSimpleMathTokens(result)
        // Word-phrase math ("x squared", "divided by") is tuned for short,
        // deliberate user input; running it over long assistant prose risks
        // mangling ordinary sentences. Gated behind the same
        // `MathNotationDetector` check `MainChatWindowView` already uses for
        // its live "Convert" banner, so this only fires where the rest of
        // the app already considers the text math-shaped.
        if role == .user, MathNotationDetector.detects(result) {
            result = MathNotationConverter.convert(result)
        }
        for (placeholder, original) in placeholders {
            result = result.replacingOccurrences(of: placeholder, with: original)
        }
        return result
    }

    // MARK: - Protecting non-math spans

    /// Fenced code blocks, inline code, and URLs are replaced with opaque
    /// placeholders before any math transform runs, then restored verbatim
    /// afterward — the same protect-then-restore shape
    /// `MathNotationConverter.protectDerivativeNotation` already uses in
    /// this codebase for `dy/dx`, reused here for a different set of spans.
    private static func maskProtectedSpans(_ text: String) -> (String, [String: String]) {
        var result = text
        var placeholders: [String: String] = [:]
        var counter = 0
        for pattern in [#"```[\s\S]*?```"#, #"`[^`\n]+`"#, #"https?://\S+"#] {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let matches = regex.matches(in: result, range: NSRange(location: 0, length: (result as NSString).length))
            for match in matches.reversed() {
                guard let range = Range(match.range, in: result) else { continue }
                let placeholder = "\u{E000}\(counter)\u{E001}"
                counter += 1
                placeholders[placeholder] = String(result[range])
                result.replaceSubrange(range, with: placeholder)
            }
        }
        return (result, placeholders)
    }

    // MARK: - LaTeX spans ($…$, \(…\), \[…\])

    /// Only matches *closed* delimiters, so a still-streaming, unfinished
    /// span like `$\frac{1` is left untouched until the closing delimiter
    /// arrives on a later update.
    private static let latexSpanPatterns = [
        #"\$([^$\n]+)\$"#,
        #"\\\(([\s\S]+?)\\\)"#,
        #"\\\[([\s\S]+?)\\\]"#,
    ]

    private static func convertLatexSpans(_ text: String) -> String {
        var result = text
        for pattern in latexSpanPatterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let matches = regex.matches(in: result, range: NSRange(location: 0, length: (result as NSString).length))
            for match in matches.reversed() {
                guard let fullRange = Range(match.range, in: result), let argRange = Range(match.range(at: 1), in: result) else { continue }
                result.replaceSubrange(fullRange, with: convertLatex(String(result[argRange])))
            }
        }
        return result
    }

    /// Best-effort LaTeX → Unicode: the handful of commands
    /// `EquationTextSerializer.latex(_:)` itself emits, plus the common ones
    /// a model tends to write unprompted. An unrecognized command is left
    /// as-is rather than guessed at.
    private static func convertLatex(_ latex: String) -> String {
        var result = latex
        result = replacingLatexCommand(result, command: "frac", argCount: 2) { args in
            "(\(convertLatex(args[0])))/(\(convertLatex(args[1])))"
        }
        result = replacingLatexCommand(result, command: "sqrt", argCount: 1) { args in
            "√(\(convertLatex(args[0])))"
        }
        result = convertLatexIntegral(result, command: "int", symbol: "∫")
        result = convertLatexIntegral(result, command: "iint", symbol: "∬")
        result = convertLatexIntegral(result, command: "oint", symbol: "∮")
        result = convertLatexBoundedCommand(result, command: "sum", symbol: "Σ")
        result = convertLatexBoundedCommand(result, command: "prod", symbol: "Π")
        result = convertLatexBoundedCommand(result, command: "lim", symbol: "lim")
        result = replacingSimple(result, [
            "\\cdot": "·", "\\times": "×", "\\div": "÷",
            "\\leq": "≤", "\\geq": "≥", "\\neq": "≠", "\\approx": "≈", "\\pm": "±",
            "\\pi": "π", "\\theta": "θ", "\\infty": "∞", "\\Delta": "Δ", "\\partial": "∂",
            "\\to": "→", "\\,": " ", "\\;": " ", "\\!": "",
        ])
        result = convertSimpleMathTokens(result)
        return result
    }

    private static func convertLatexIntegral(_ text: String, command: String, symbol: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"\\\#(command)(?:_(\{[^{}]*\}|\S))?(?:\^(\{[^{}]*\}|\S))?"#) else { return text }
        var result = text
        let matches = regex.matches(in: result, range: NSRange(location: 0, length: (result as NSString).length))
        for match in matches.reversed() {
            guard let fullRange = Range(match.range, in: result) else { continue }
            let lower = captured(match, group: 1, in: result)
            let upper = captured(match, group: 2, in: result)
            var replacement = symbol
            if let lower, let upper {
                replacement += EquationTextSerializer.unicodeSubscript(convertLatex(stripBraces(lower))) + EquationTextSerializer.unicodeSuperscript(convertLatex(stripBraces(upper)))
            }
            // No synthetic trailing space: LaTeX a model writes almost
            // always already has one before the integrand/addend (`\int_0^1
            // x\,dx`), and adding a second one here would double it up.
            result.replaceSubrange(fullRange, with: replacement)
        }
        return result
    }

    private static func convertLatexBoundedCommand(_ text: String, command: String, symbol: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"\\\#(command)(?:_(\{[^{}]*\}|\S))?(?:\^(\{[^{}]*\}|\S))?"#) else { return text }
        var result = text
        let matches = regex.matches(in: result, range: NSRange(location: 0, length: (result as NSString).length))
        for match in matches.reversed() {
            guard let fullRange = Range(match.range, in: result) else { continue }
            let lower = captured(match, group: 1, in: result)
            let upper = captured(match, group: 2, in: result)
            var replacement = symbol
            if let lower { replacement += " \(stripBraces(lower))" }
            if let upper { replacement += command == "lim" ? "→\(stripBraces(upper))" : "..\(stripBraces(upper))" }
            result.replaceSubrange(fullRange, with: replacement)
        }
        return result
    }

    private static func captured(_ match: NSTextCheckingResult, group: Int, in text: String) -> String? {
        guard match.numberOfRanges > group, let range = Range(match.range(at: group), in: text) else { return nil }
        return String(text[range])
    }

    private static func stripBraces(_ text: String) -> String {
        guard text.hasPrefix("{"), text.hasSuffix("}") else { return text }
        return String(text.dropFirst().dropLast())
    }

    private static func replacingSimple(_ text: String, _ table: [String: String]) -> String {
        var result = text
        for (from, to) in table {
            result = result.replacingOccurrences(of: from, with: to)
        }
        return result
    }

    /// Replaces every closed `\command{arg1}{arg2}…` occurrence, matching
    /// braces by depth so a nested argument like `\frac{x+1}{y^2}` extracts
    /// correctly. An occurrence with too few arguments (truncated mid-stream)
    /// is left exactly as written rather than guessed at.
    private static func replacingLatexCommand(_ text: String, command: String, argCount: Int, replace: ([String]) -> String) -> String {
        var result = text
        var searchStart = result.startIndex
        while let commandRange = result.range(of: "\\\(command)", range: searchStart..<result.endIndex) {
            var cursor = commandRange.upperBound
            var args: [String] = []
            while args.count < argCount, cursor < result.endIndex, result[cursor] == "{" {
                guard let (arg, after) = extractBraced(result, openingAt: cursor) else { break }
                args.append(arg)
                cursor = after
            }
            guard args.count == argCount else {
                searchStart = commandRange.upperBound
                continue
            }
            let replacement = replace(args)
            result.replaceSubrange(commandRange.lowerBound..<cursor, with: replacement)
            searchStart = result.index(commandRange.lowerBound, offsetBy: replacement.count, limitedBy: result.endIndex) ?? result.endIndex
        }
        return result
    }

    private static func extractBraced(_ text: String, openingAt start: String.Index) -> (String, String.Index)? {
        guard text[start] == "{" else { return nil }
        var depth = 0
        var index = start
        var content = ""
        while index < text.endIndex {
            let character = text[index]
            if character == "{" {
                depth += 1
                if depth > 1 { content.append(character) }
            } else if character == "}" {
                depth -= 1
                if depth == 0 { return (content, text.index(after: index)) }
                content.append(character)
            } else {
                content.append(character)
            }
            index = text.index(after: index)
        }
        return nil
    }

    // MARK: - Plain-text phrase grammar (inverse of `EquationTextSerializer.llmText`)

    private static func convertPhrases(_ text: String) -> String {
        var result = text
        result = replacing(result, pattern: #"long division:\s*(?<dividend>[^/\n]+?)\s*/\s*(?<divisor>[^\n.;]+)"#) { groups in
            "\(convertSimpleMathTokens(groups["divisor"]!.trimmed))⟌\(convertSimpleMathTokens(groups["dividend"]!.trimmed))"
        }
        result = replacing(result, pattern: #"(?i)integral from (?<lower>\S+) to (?<upper>\S+) of (?<expr>.+?)(?=[.,;\n]|$)"#) { groups in
            "∫" + EquationTextSerializer.unicodeSubscript(groups["lower"]!.trimmed) + EquationTextSerializer.unicodeSuperscript(groups["upper"]!.trimmed) + " " + convertSimpleMathTokens(groups["expr"]!.trimmed)
        }
        result = replacing(result, pattern: #"(?i)double integral of (?<expr>.+?)(?=[.,;\n]|$)"#) { groups in
            "∬ " + convertSimpleMathTokens(groups["expr"]!.trimmed)
        }
        result = replacing(result, pattern: #"(?i)contour integral of (?<expr>.+?)(?=[.,;\n]|$)"#) { groups in
            "∮ " + convertSimpleMathTokens(groups["expr"]!.trimmed)
        }
        result = replacing(result, pattern: #"(?i)integral of (?<expr>.+?)(?=[.,;\n]|$)"#) { groups in
            "∫ " + convertSimpleMathTokens(groups["expr"]!.trimmed)
        }
        result = replacing(result, pattern: #"(?i)partial derivative with respect to (?<var>[a-zA-Z]) of (?<expr>.+?)(?=[.,;\n]|$)"#) { groups in
            "∂/∂\(groups["var"]!) " + convertSimpleMathTokens(groups["expr"]!.trimmed)
        }
        result = replacing(result, pattern: #"(?i)(?<ordinal>second |third |fourth )?derivative with respect to (?<var>[a-zA-Z]) of (?<expr>.+?)(?=[.,;\n]|$)"#) { groups in
            let mark = String(repeating: "′", count: order(forOrdinal: groups["ordinal"]) - 1)
            let variable = groups["var"]!
            return "d\(mark)/d\(variable)\(mark) " + convertSimpleMathTokens(groups["expr"]!.trimmed)
        }
        result = replacing(result, pattern: #"(?i)limit as (?<var>[a-zA-Z]) -> (?<target>\S+) of (?<expr>.+?)(?=[.,;\n]|$)"#) { groups in
            "lim \(groups["var"]!)→\(convertSimpleMathTokens(groups["target"]!)) " + convertSimpleMathTokens(groups["expr"]!.trimmed)
        }
        result = replacing(result, pattern: #"(?i)sum from (?<var>[a-zA-Z]) = (?<lower>\S+) to (?<upper>\S+) of (?<expr>.+?)(?=[.,;\n]|$)"#) { groups in
            "Σ \(groups["var"]!)=\(groups["lower"]!)..\(groups["upper"]!) " + convertSimpleMathTokens(groups["expr"]!.trimmed)
        }
        result = replacing(result, pattern: #"(?i)product from (?<var>[a-zA-Z]) = (?<lower>\S+) to (?<upper>\S+) of (?<expr>.+?)(?=[.,;\n]|$)"#) { groups in
            "Π \(groups["var"]!)=\(groups["lower"]!)..\(groups["upper"]!) " + convertSimpleMathTokens(groups["expr"]!.trimmed)
        }
        return result
    }

    private static func order(forOrdinal text: String?) -> Int {
        switch text?.trimmed.lowercased() {
        case "second": return 2
        case "third": return 3
        case "fourth": return 4
        default: return 1
        }
    }

    // MARK: - Narrow, always-safe token conversions

    /// Applied both inside confirmed math spans/phrases and globally on the
    /// rest of the message — each pattern is specific enough (word-boundary
    /// symbol names, `sqrt(`, a bare caret exponent) that it essentially
    /// never fires inside ordinary prose. Bare `*`/`/` are deliberately not
    /// included here: those are only safe to repoint at `×`/`÷` once a span
    /// is already known to be math, which `MathExpressionBeautifier.beautify`
    /// (called from the phrase/LaTeX converters above, never from here) handles.
    private static func convertSimpleMathTokens(_ text: String) -> String {
        var result = text
        result = MathExpressionBeautifier.replaceSqrt(result)
        result = replacing(result, pattern: #"\^(?<exp>\d+)"#) { groups in
            EquationTextSerializer.unicodeSuperscript(groups["exp"] ?? "")
        }
        result = replacing(result, pattern: #"(?i)\bpi\b"#) { _ in "π" }
        result = replacing(result, pattern: #"(?i)\btheta\b"#) { _ in "θ" }
        result = replacing(result, pattern: #"(?i)\binfinity\b"#) { _ in "∞" }
        result = result.replacingOccurrences(of: "<=", with: "≤")
        result = result.replacingOccurrences(of: ">=", with: "≥")
        result = result.replacingOccurrences(of: "!=", with: "≠")
        result = result.replacingOccurrences(of: "+/-", with: "±")
        result = replacing(result, pattern: #"(?i)approximately equals"#) { _ in "≈" }
        result = replacing(result, pattern: #"(\d)\s*degrees\b"#) { groups in "\(groups["1"]!)°" }
        return result
    }

    // MARK: - Regex helper

    /// Runs `pattern` (named capture groups only) over `text`, calling
    /// `build` with each match's named groups and splicing in the result.
    private static func replacing(_ text: String, pattern: String, build: ([String: String]) -> String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let nsText = text as NSString
        var result = text
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        for match in matches.reversed() {
            guard let fullRange = Range(match.range, in: result) else { continue }
            var groups: [String: String] = [:]
            for name in ["dividend", "divisor", "lower", "upper", "expr", "var", "target", "ordinal", "exp"] {
                let groupRange = match.range(withName: name)
                if groupRange.location != NSNotFound, let range = Range(groupRange, in: text) {
                    groups[name] = String(text[range])
                }
            }
            result.replaceSubrange(fullRange, with: build(groups))
        }
        return result
    }
}

// `nonisolated` because this file's default (module-wide `MainActor`
// isolation) would otherwise make this unusable from `EquationTextPrettifier`
// itself, which is declared `nonisolated` so it can run off the main actor.
private nonisolated extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
