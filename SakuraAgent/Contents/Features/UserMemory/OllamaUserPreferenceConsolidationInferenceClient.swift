import Foundation

/// Calls Ollama through the shared `OllamaOneShotChatClient`, constraining
/// the reply to `{"preferences": [{"key", "category", "value"}]}` via
/// Ollama's JSON-schema `format` field — same convention as
/// `OllamaUserPreferenceExtractionInferenceClient`, just for the
/// whole-store consolidation pass instead of a single-turn extraction.
nonisolated struct OllamaUserPreferenceConsolidationInferenceClient: UserPreferenceConsolidationInferenceClient {
    private let chatClient: OllamaOneShotChatClient

    private static let responseSchema: [String: Any] = [
        "type": "object",
        "properties": [
            "preferences": [
                "type": "array",
                "items": [
                    "type": "object",
                    "properties": [
                        "key": ["type": "string"],
                        "category": ["type": "string", "enum": ["communication_style", "background", "goal", "subject_focus", "other"]],
                        "value": ["type": "string"],
                    ],
                    "required": ["key", "category", "value"],
                ],
            ],
        ],
        "required": ["preferences"],
    ]

    init(chatClient: OllamaOneShotChatClient = OllamaOneShotChatClient()) {
        self.chatClient = chatClient
    }

    func consolidate(systemPrompt: String, userPrompt: String, modelName: String, numCtx: Int) async throws -> String {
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
