import Foundation

/// What a reply committed to, if anything. `EnsembleVerifier`'s math path
/// uses this to know what to compare against `PythonMathSolver`'s ground
/// truth — the student might still be mid-hint (`hasFinalAnswer == false`),
/// in which case there's nothing to check yet.
nonisolated struct StatedAnswerExtraction: Equatable, Sendable {
    let hasFinalAnswer: Bool
    let statedAnswer: String
}

private struct StatedAnswerExtractionReply: Decodable {
    let hasFinalAnswer: Bool
    let statedAnswer: String

    enum CodingKeys: String, CodingKey {
        case hasFinalAnswer = "has_final_answer"
        case statedAnswer = "stated_answer"
    }
}

nonisolated protocol StatedAnswerExtractionInferenceClient: Sendable {
    func extract(systemPrompt: String, userPrompt: String, modelName: String, numCtx: Int) async throws -> String
}

/// Reads an already-given reply and extracts whether it committed to a
/// specific final answer yet — never judges correctness itself, only
/// extracts what was said, so `EnsembleVerifier` can compare it against
/// `PythonMathSolver`'s deterministic result.
nonisolated struct StatedAnswerExtractor {
    private let client: any StatedAnswerExtractionInferenceClient
    private let modelName: String
    private let numCtx: Int

    init(
        client: any StatedAnswerExtractionInferenceClient = OllamaStatedAnswerExtractionInferenceClient(),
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
    func extract(assistantReply: String, language: SupportedLanguage, modelName: String? = nil) async -> StatedAnswerExtraction? {
        let systemPrompt = Self.buildSystemPrompt(language: language)
        let effectiveModelName = modelName ?? self.modelName
        guard
            let raw = try? await client.extract(systemPrompt: systemPrompt, userPrompt: assistantReply, modelName: effectiveModelName, numCtx: numCtx),
            let data = Self.stripReasoning(raw).data(using: .utf8),
            let reply = try? JSONDecoder().decode(StatedAnswerExtractionReply.self, from: data)
        else {
            return nil
        }
        return StatedAnswerExtraction(hasFinalAnswer: reply.hasFinalAnswer, statedAnswer: reply.statedAnswer)
    }

    /// `deepseek-r1` wraps its chain of thought in `<think>...</think>`
    /// before the actual reply, same as `HomeworkAnswerChecker`.
    static func stripReasoning(_ raw: String) -> String {
        guard let thinkEnd = raw.range(of: "</think>") else { return raw }
        return String(raw[thinkEnd.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func buildSystemPrompt(language: SupportedLanguage) -> String {
        switch language {
        case .english:
            return """
            Read the assistant reply below. Decide whether it has already committed to a \
            specific final numeric answer (not just a hint, a method explanation, or a \
            question back to the student). Reply with JSON only: \
            {"has_final_answer": true or false, "stated_answer": "<the exact final answer \
            stated, or '' if none>"}.
            """
        case .japanese:
            return """
            以下のアシスタントの返答を読んでください。すでに具体的な最終的な数値の答えを述べて\
            いるかどうかを判断してください（ヒントや方法の説明、生徒への質問だけの場合は含みませ\
            ん）。JSONのみで返答してください: \
            {"has_final_answer": true または false, "stated_answer": "<述べられた正確な最終\
            的な答え。なければ ''>"}.
            """
        }
    }
}
