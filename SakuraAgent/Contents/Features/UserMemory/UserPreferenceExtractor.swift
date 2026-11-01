import Foundation

/// Narrow seam for "ask a model whether this exchange revealed a durable
/// user preference," so `UserPreferenceExtractor` is testable without a
/// real Ollama server — same shape as every other extraction client in
/// this codebase (`StatedAnswerExtractionInferenceClient`,
/// `MathExpressionExtractionInferenceClient`).
nonisolated protocol UserPreferenceExtractionInferenceClient: Sendable {
    func extract(systemPrompt: String, userPrompt: String, modelName: String, numCtx: Int) async throws -> String
}

private struct UserPreferenceExtractionReply: Decodable {
    struct Item: Decodable { let key: String; let category: String; let value: String }
    let preferences: [Item]
}

/// Looks at one completed user/assistant exchange and decides whether it
/// revealed anything durable about the user worth remembering for future,
/// unrelated conversations — never the current problem's specifics.
/// `UserPreferenceLearningPostGenerationTask` runs this after every
/// assistant turn and upserts whatever comes back into
/// `UserPreferenceMemoryStore`.
nonisolated struct UserPreferenceExtractor {
    private let client: any UserPreferenceExtractionInferenceClient
    private let modelName: String
    private let numCtx: Int

    init(
        client: any UserPreferenceExtractionInferenceClient = OllamaUserPreferenceExtractionInferenceClient(),
        modelName: String = "qwen3:8b",
        numCtx: Int = 2048
    ) {
        self.client = client
        self.modelName = modelName
        self.numCtx = numCtx
    }

    /// `existingKeys` lets the prompt ask the model to reuse a key it
    /// already knows about rather than mint a near-duplicate for the same
    /// fact — the first line of defense against the memory contradicting
    /// or duplicating itself; `UserPreferenceMemoryStore.upsert`'s own key
    /// normalization is the second.
    func extract(userMessage: String, assistantReply: String, existingKeys: [String]) async -> [UserPreferenceFact] {
        let knownKeysText = existingKeys.isEmpty ? "(none yet)" : existingKeys.joined(separator: ", ")
        let userPrompt = """
        Known preference keys already stored: \(knownKeysText)

        User: \(userMessage)
        Assistant: \(assistantReply)
        """
        guard
            let raw = try? await client.extract(systemPrompt: Self.systemPrompt, userPrompt: userPrompt, modelName: modelName, numCtx: numCtx),
            let data = raw.data(using: .utf8),
            let reply = try? JSONDecoder().decode(UserPreferenceExtractionReply.self, from: data)
        else {
            return []
        }
        return reply.preferences
            .filter { !$0.key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .map { UserPreferenceFact(key: $0.key, category: $0.category, value: $0.value) }
    }

    private static let systemPrompt = """
    You watch one exchange between a user and an AI tutoring app and decide whether it \
    reveals anything durable and worth remembering about the user for future, unrelated \
    conversations: their background (grade level, subject, native language), an ongoing \
    goal, or a lasting preference about how they want things explained (concise vs \
    step-by-step, wants to try first before being given an answer, etc).

    Never extract anything specific to this one exchange's topic or problem — "is solving \
    a quadratic equation right now" is not durable, "is a 10th grader taking Algebra II" is. \
    If nothing durable was revealed, return an empty preferences array.

    If this updates something already known, reuse the exact same key from the list given \
    instead of inventing a new one for the same fact.

    Reply with JSON only: {"preferences": [{"key": "<short_snake_case_key>", "category": \
    "<communication_style|background|goal|subject_focus|other>", "value": "<one short \
    sentence>"}]}. Return at most 3 items.
    """
}
