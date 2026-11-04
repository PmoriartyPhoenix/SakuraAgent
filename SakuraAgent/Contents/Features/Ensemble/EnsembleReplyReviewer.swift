import Foundation

/// A second model's verdict on an already-given reply: whether it agrees,
/// and if not, a short, already-localized note explaining why — safe to
/// show as-is in `EnsembleStatusView`'s disputed card.
nonisolated struct EnsembleReviewResult: Equatable, Sendable {
    let agrees: Bool
    let note: String
}

private struct EnsembleReviewReply: Decodable {
    let agrees: Bool
    let note: String
}

nonisolated protocol EnsembleReviewInferenceClient: Sendable {
    func review(systemPrompt: String, userPrompt: String, modelName: String, numCtx: Int) async throws -> String
}

/// Ensemble's general-purpose second-model check: given the question, the
/// reply, and optional evidence (web search snippets, for Homework
/// Helper's non-math claims), asks a different model whether it agrees.
/// Used for every mode's plain review and for Homework Helper's
/// web-fact-checked review — not for math, which `EnsembleVerifier`
/// checks deterministically via `PythonMathSolver` instead.
nonisolated struct EnsembleReplyReviewer {
    private let client: any EnsembleReviewInferenceClient
    private let modelName: String
    private let numCtx: Int

    init(
        client: any EnsembleReviewInferenceClient = OllamaEnsembleReviewInferenceClient(),
        modelName: String = "deepseek-r1:8b",
        numCtx: Int = 4096
    ) {
        self.client = client
        self.modelName = modelName
        self.numCtx = numCtx
    }

    /// `modelName`, when given, overrides the instance default — lets
    /// `EnsembleVerifier` route this call to whichever model the auto
    /// router picked for this specific question, excluding whichever
    /// model already answered it.
    ///
    /// `userPreferencesContext`, when given, is the identical learned-
    /// preferences block `ChatRuntimeCoordinator` folded into the primary
    /// model's system prompt — passed through unchanged so the checker
    /// judges the reply against the same understanding of the user (e.g.
    /// not flagging an answer simplified for a known grade level as
    /// wrong), rather than an independently-decided notion of it.
    func review(question: String, reply: String, evidence: String?, language: SupportedLanguage, modelName: String? = nil, userPreferencesContext: String? = nil) async -> EnsembleReviewResult? {
        let systemPrompt = Self.buildSystemPrompt(language: language)
        let userPrompt = Self.buildUserPrompt(question: question, reply: reply, evidence: evidence, language: language, userPreferencesContext: userPreferencesContext)
        let effectiveModelName = modelName ?? self.modelName
        guard
            let raw = try? await client.review(systemPrompt: systemPrompt, userPrompt: userPrompt, modelName: effectiveModelName, numCtx: numCtx),
            let data = Self.stripReasoning(raw).data(using: .utf8),
            let decoded = try? JSONDecoder().decode(EnsembleReviewReply.self, from: data)
        else {
            return nil
        }
        return EnsembleReviewResult(agrees: decoded.agrees, note: decoded.note)
    }

    static func stripReasoning(_ raw: String) -> String {
        guard let thinkEnd = raw.range(of: "</think>") else { return raw }
        return String(raw[thinkEnd.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func buildSystemPrompt(language: SupportedLanguage) -> String {
        switch language {
        case .english:
            return """
            You are independently double-checking another assistant's reply to a question, \
            optionally given some web search evidence. Decide whether the reply is accurate \
            and relevant. If evidence is given and the reply contradicts it, or the reply is \
            simply wrong, disagree. Reply with JSON only: \
            {"agrees": true or false, \
            "note": "<if disagreeing, a short, friendly correction a family member could read; \
            '' if agreeing>"}.
            """
        case .japanese:
            return """
            あなたは別のアシスタントが質問にした返答を、独立して確認しています。ウェブ検索の証拠\
            が与えられる場合もあります。返答が正確で質問に関連しているかを判断してください。証拠\
            が与えられていて返答がそれと矛盾する場合、または返答が単純に間違っている場合は同意し\
            ないでください。JSONのみで返答してください: \
            {"agrees": true または false, \
            "note": "<同意しない場合、家族が読める短くやさしい訂正文。同意する場合は ''>"}.
            """
        }
    }

    static func buildUserPrompt(question: String, reply: String, evidence: String?, language: SupportedLanguage, userPreferencesContext: String? = nil) -> String {
        switch language {
        case .english:
            var prompt = "Question: \(question)\nReply: \(reply)"
            if let evidence { prompt += "\nWeb search evidence:\n\(evidence)" }
            if let userPreferencesContext { prompt += "\n\n\(userPreferencesContext)" }
            return prompt
        case .japanese:
            var prompt = "質問: \(question)\n返答: \(reply)"
            if let evidence { prompt += "\nウェブ検索の証拠:\n\(evidence)" }
            if let userPreferencesContext { prompt += "\n\n\(userPreferencesContext)" }
            return prompt
        }
    }
}
