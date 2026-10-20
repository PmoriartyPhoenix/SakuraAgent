import Foundation

/// A split of a chat message `HomeworkAnswerPatternDetector` flagged as
/// looking like a problem stated together with an answer. A best-effort
/// guess, not a parser — shown editable in the "Check my answer" popup so
/// a misparse (or an empty `answer`, when the split couldn't find one) can
/// be corrected before the check actually runs.
nonisolated struct HomeworkAnswerSplit: Equatable, Sendable {
    let problem: String
    let answer: String
}

/// Pure, bilingual (EN/JA) heuristic deciding whether a Homework Helper
/// chat message should pop up the "Check my answer" flow instead of going
/// through the normal teaching reply — fires only on one of three things,
/// never on a standing affordance: an equation stated together with an
/// answer, a question stated together with an answer, or an explicit
/// check-my-answer phrase. A heuristic by design, same spirit as
/// `WebSearchQueryPolicy`'s fixed-prefix query rewrite — not a full parser,
/// and deliberately conservative (false negatives just mean the normal
/// teaching flow runs instead, which is always safe).
nonisolated enum HomeworkAnswerPatternDetector {
    private static let explicitCheckPhrases: [SupportedLanguage: [String]] = [
        .english: ["check my answer", "is this right", "is that right", "is this correct", "did i get it right", "am i right"],
        .japanese: ["答えを確認して", "これで合ってる", "これで合っていますか", "あっていますか", "合っていますか"],
    ]

    private static let answerIndicatorPhrases: [SupportedLanguage: [String]] = [
        .english: ["is it ", "is that ", "i think it's", "i think it is", "my answer is"],
        .japanese: ["ですか", "ですよね"],
    ]

    static func detects(_ message: String, language: SupportedLanguage) -> Bool {
        containsExplicitCheckPhrase(message, language: language)
            || containsEquationWithStatedAnswer(message)
            || containsQuestionWithStatedAnswer(message, language: language)
    }

    static func containsExplicitCheckPhrase(_ message: String, language: SupportedLanguage) -> Bool {
        let lowered = message.lowercased()
        return (explicitCheckPhrases[language] ?? []).contains { lowered.contains($0.lowercased()) }
    }

    /// An equation (contains "=" with a letter variable on one side)
    /// followed, later in the same message, by a second "variable = value"
    /// clause stating an answer — e.g. "2x + 3 = 11, x = 4".
    static func containsEquationWithStatedAnswer(_ message: String) -> Bool {
        let equalsCount = message.filter { $0 == "=" }.count
        guard equalsCount >= 2 else { return false }
        return message.range(of: #"[\p{L}]\s*="#, options: .regularExpression) != nil
    }

    /// A question together with a short clause stating what the asker
    /// believes the answer is.
    static func containsQuestionWithStatedAnswer(_ message: String, language: SupportedLanguage) -> Bool {
        guard message.contains("?") || message.contains("?") else { return false }
        let lowered = message.lowercased()
        return (answerIndicatorPhrases[language] ?? []).contains { lowered.contains($0) }
    }

    /// Best-effort problem/answer split for the popup's editable fields —
    /// finds the last "=" and treats the clause it's in (back to the
    /// previous `,`/`.`/`?`) as the stated answer, everything before that
    /// as the problem. Falls back to the whole message as `problem` with
    /// an empty `answer` when no such split is found, e.g. for a
    /// non-equation question-with-answer message.
    static func split(_ message: String) -> HomeworkAnswerSplit {
        guard let lastEqualsRange = message.range(of: "=", options: .backwards) else {
            return HomeworkAnswerSplit(problem: message, answer: "")
        }
        let beforeEquals = message[..<lastEqualsRange.lowerBound]
        let clauseStart = beforeEquals.rangeOfCharacter(from: CharacterSet(charactersIn: ",.?"), options: .backwards)?.upperBound ?? message.startIndex
        let trimSet = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",."))
        let problem = String(message[..<clauseStart]).trimmingCharacters(in: trimSet)
        let answer = String(message[clauseStart...]).trimmingCharacters(in: trimSet)
        guard !problem.isEmpty, !answer.isEmpty else {
            return HomeworkAnswerSplit(problem: message, answer: "")
        }
        return HomeworkAnswerSplit(problem: problem, answer: answer)
    }
}
