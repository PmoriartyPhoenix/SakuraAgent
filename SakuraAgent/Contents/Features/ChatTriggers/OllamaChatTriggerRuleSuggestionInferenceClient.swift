import Foundation

/// Calls Ollama through the shared `OllamaOneShotChatClient`, constraining
/// the reply to `{"trigger_phrase", "summary", "instruction"}` via Ollama's
/// JSON-schema `format` field — same convention as
/// `OllamaMathExpressionExtractionInferenceClient`.
nonisolated struct OllamaChatTriggerRuleSuggestionInferenceClient: ChatTriggerRuleSuggestionInferenceClient {
    private let chatClient: OllamaOneShotChatClient

    private static let responseSchema: [String: Any] = [
        "type": "object",
        "properties": [
            "trigger_phrase": ["type": "string"],
            "summary": ["type": "string"],
            "instruction": ["type": "string"],
        ],
        "required": ["trigger_phrase", "summary", "instruction"],
    ]

    init(chatClient: OllamaOneShotChatClient = OllamaOneShotChatClient()) {
        self.chatClient = chatClient
    }

    func suggest(systemPrompt: String, userPrompt: String, modelName: String, numCtx: Int) async throws -> String {
        try await chatClient.send(
            systemPrompt: systemPrompt,
            userPrompt: userPrompt,
            modelName: modelName,
            numCtx: numCtx,
            temperature: 0.3,
            responseSchema: Self.responseSchema
        )
    }
}
