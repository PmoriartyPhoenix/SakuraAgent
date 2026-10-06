import Foundation

/// Calls Ollama through the shared `OllamaOneShotChatClient`, constraining
/// the reply to `{"help_text": "...", "suggested_prompts": [...]}` via
/// Ollama's JSON-schema `format` field. Kept in its own file, separate
/// from `StepGuidanceGenerator`'s testable logic — like Phase 2's
/// `OllamaRouterInferenceClient`, a real network call isn't something a
/// unit test can exercise, and splitting it out keeps that fact from
/// dragging down the generator's own coverage number.
nonisolated struct OllamaStepGuidanceInferenceClient: StepGuidanceInferenceClient {
    private let chatClient: OllamaOneShotChatClient

    private static let responseSchema: [String: Any] = [
        "type": "object",
        "properties": [
            "help_text": ["type": "string"],
            "suggested_prompts": ["type": "array", "items": ["type": "string"]],
        ],
        "required": ["help_text", "suggested_prompts"],
    ]

    init(chatClient: OllamaOneShotChatClient = OllamaOneShotChatClient()) {
        self.chatClient = chatClient
    }

    func generateGuidance(systemPrompt: String, userPrompt: String, modelName: String, numCtx: Int) async throws -> String {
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
