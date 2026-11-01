import Foundation

/// Calls Ollama through the shared `OllamaOneShotChatClient`, constraining
/// the reply to `{"is_safe", "reason"}` via Ollama's JSON-schema `format`
/// field — same convention as every other Ollama inference client in this
/// codebase.
nonisolated struct OllamaPromptSafetyInferenceClient: PromptSafetyInferenceClient {
    private let chatClient: OllamaOneShotChatClient

    private static let responseSchema: [String: Any] = [
        "type": "object",
        "properties": [
            "is_safe": ["type": "boolean"],
            "reason": ["type": "string"],
        ],
        "required": ["is_safe", "reason"],
    ]

    init(chatClient: OllamaOneShotChatClient = OllamaOneShotChatClient()) {
        self.chatClient = chatClient
    }

    func check(systemPrompt: String, userPrompt: String, modelName: String, numCtx: Int) async throws -> String {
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
