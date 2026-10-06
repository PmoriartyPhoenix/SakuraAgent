import Foundation

/// Calls Ollama through the shared `OllamaOneShotChatClient`, constraining
/// the reply to `{"correct_answer", "verdict", "hint", "confidence"}` via
/// Ollama's JSON-schema `format` field. Kept in its own file, separate
/// from `HomeworkAnswerChecker`'s testable logic — same reason as Phase
/// 5/6's Ollama network clients: a real network call isn't something a
/// unit test can exercise, and splitting it out keeps that fact from
/// dragging down the checker's own coverage number.
nonisolated struct OllamaHomeworkCheckerInferenceClient: HomeworkCheckerInferenceClient {
    private let chatClient: OllamaOneShotChatClient

    private static let responseSchema: [String: Any] = [
        "type": "object",
        "properties": [
            "correct_answer": ["type": "string"],
            "verdict": ["type": "string", "enum": ["correct", "not_yet"]],
            "hint": ["type": "string"],
            "confidence": ["type": "string", "enum": ["high", "low"]],
        ],
        "required": ["correct_answer", "verdict", "hint", "confidence"],
    ]

    init(chatClient: OllamaOneShotChatClient = OllamaOneShotChatClient()) {
        self.chatClient = chatClient
    }

    func checkAnswer(systemPrompt: String, userPrompt: String, modelName: String, numCtx: Int) async throws -> String {
        try await chatClient.send(
            systemPrompt: systemPrompt,
            userPrompt: userPrompt,
            modelName: modelName,
            numCtx: numCtx,
            temperature: 0,
            responseSchema: Self.responseSchema
        )
    }
}
