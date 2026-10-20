import Foundation

/// Calls Ollama through the shared `OllamaOneShotChatClient`, constraining
/// the reply to `{"agrees", "note"}` via Ollama's JSON-schema `format`
/// field. Kept in its own file, separate from `EnsembleReplyReviewer`'s
/// testable logic, same reason as every other real Ollama network client
/// in this codebase.
nonisolated struct OllamaEnsembleReviewInferenceClient: EnsembleReviewInferenceClient {
    private let chatClient: OllamaOneShotChatClient

    private static let responseSchema: [String: Any] = [
        "type": "object",
        "properties": [
            "agrees": ["type": "boolean"],
            "note": ["type": "string"],
        ],
        "required": ["agrees", "note"],
    ]

    init(chatClient: OllamaOneShotChatClient = OllamaOneShotChatClient()) {
        self.chatClient = chatClient
    }

    func review(systemPrompt: String, userPrompt: String, modelName: String, numCtx: Int) async throws -> String {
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
