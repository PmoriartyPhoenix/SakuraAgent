import Foundation

/// Post-processes a hint to catch the privately-computed correct answer
/// leaking into it (plan: "`HomeworkGuardrailFilter`: post-processes model
/// output to catch leaked final answers... regenerates or redacts with a
/// hint instead"). Redaction, not regeneration — there's no conversation
/// loop at this layer to ask the model to try again; a generic fallback
/// hint is substituted instead.
nonisolated struct HomeworkGuardrailFilter {
    /// Returns `hint` unchanged if it doesn't contain `correctAnswer`;
    /// otherwise returns a generic fallback hint instead.
    func filterHint(_ hint: String, correctAnswer: String, language: SupportedLanguage) -> String {
        guard Self.leaksAnswer(hint, correctAnswer: correctAnswer) else { return hint }
        return Self.fallbackHint(language: language)
    }

    /// Whitespace/case-insensitive containment check. An empty
    /// `correctAnswer` never counts as a leak — `"".contains("")` would
    /// otherwise make every hint look like a leak.
    private static func leaksAnswer(_ hint: String, correctAnswer: String) -> Bool {
        let normalizedAnswer = normalize(correctAnswer)
        guard !normalizedAnswer.isEmpty else { return false }
        return normalize(hint).contains(normalizedAnswer)
    }

    private static func normalize(_ text: String) -> String {
        text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func fallbackHint(language: SupportedLanguage) -> String {
        switch language {
        case .english:
            return "Try working through the next step yourself, using what you already know — I can't show this hint as written."
        case .japanese:
            return "すでに知っていることを使って、次の手順を自分で試してみてください — このヒントはそのままでは表示できません。"
        }
    }
}
