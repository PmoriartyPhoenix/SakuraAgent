import Foundation

/// Calls Ollama through the shared `OllamaOneShotChatClient`, constraining
/// the reply to `{"has_final_answer", "stated_answer"}` via Ollama's
/// JSON-schema `format` field. Kept in its own file, separate from
/// `StatedAnswerExtractor`'s testable logic, same reason as every other
/// real Ollama network client in this codebase.
nonisolated struct OllamaStatedAnswerExtractionInferenceClient: StatedAnswerExtractionInferenceClient {
    private let chatClient: OllamaOneShotChatClient

    private static let responseSchema: [String: Any] = [
        "type": "object",
        "properties": [
            "has_final_answer": ["type": "boolean"],
            "stated_answer": ["type": "string"],
        ],
        "required": ["has_final_answer", "stated_answer"],
    ]

    init(chatClient: OllamaOneShotChatClient = OllamaOneShotChatClient()) {
        self.chatClient = chatClient
    }

    func extract(systemPrompt: String, userPrompt: String, modelName: String, numCtx: Int) async throws -> String {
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
