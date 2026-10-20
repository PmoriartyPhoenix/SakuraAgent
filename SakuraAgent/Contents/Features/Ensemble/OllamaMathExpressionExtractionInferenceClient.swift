import Foundation

/// Calls Ollama through the shared `OllamaOneShotChatClient`, constraining
/// the reply to `{"is_math", "kind", "expression", "variable", "latex"}`
/// via Ollama's JSON-schema `format` field. Kept in its own file, separate
/// from `MathExpressionExtractor`'s testable logic — same reason as every
/// other real Ollama network client in this codebase.
nonisolated struct OllamaMathExpressionExtractionInferenceClient: MathExpressionExtractionInferenceClient {
    private let chatClient: OllamaOneShotChatClient

    private static let responseSchema: [String: Any] = [
        "type": "object",
        "properties": [
            "is_math": ["type": "boolean"],
            "kind": ["type": "string", "enum": ["arithmetic", "equation", "none"]],
            "expression": ["type": "string"],
            "variable": ["type": "string"],
            "latex": ["type": "string"],
        ],
        "required": ["is_math", "kind", "expression", "variable", "latex"],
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
