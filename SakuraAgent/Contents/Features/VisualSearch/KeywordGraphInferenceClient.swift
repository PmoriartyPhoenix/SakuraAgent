import Foundation

/// Narrow seam for "ask a model to extract a keyword graph from search
/// results," so `KeywordGraphBuilder` is testable without a real Ollama
/// server — same shape as `ChatTriggerRuleSuggestionInferenceClient`.
nonisolated protocol KeywordGraphInferenceClient: Sendable {
    func generateGraph(systemPrompt: String, userPrompt: String, modelName: String, numCtx: Int) async throws -> String
}

/// Calls Ollama through the shared `OllamaOneShotChatClient`, constraining
/// the reply to the nodes/edges/result-links shape via Ollama's JSON-schema
/// `format` field. A longer timeout than the other one-shot clients (45s,
/// vs. the 20s default) since this reasons over several search results at
/// once rather than a short classification.
nonisolated struct OllamaKeywordGraphInferenceClient: KeywordGraphInferenceClient {
    private let chatClient: OllamaOneShotChatClient

    private static let responseSchema: [String: Any] = [
        "type": "object",
        "properties": [
            "nodes": [
                "type": "array",
                "items": [
                    "type": "object",
                    "properties": [
                        "id": ["type": "string"],
                        "label": ["type": "string"],
                        "relevance": ["type": "number"],
                    ],
                    "required": ["id", "label", "relevance"],
                ],
            ],
            "edges": [
                "type": "array",
                "items": [
                    "type": "object",
                    "properties": [
                        "source": ["type": "string"],
                        "target": ["type": "string"],
                        "prevalence": ["type": "number"],
                    ],
                    "required": ["source", "target", "prevalence"],
                ],
            ],
            "result_links": [
                "type": "array",
                "items": [
                    "type": "object",
                    "properties": [
                        "result_index": ["type": "integer"],
                        "keyword_ids": ["type": "array", "items": ["type": "string"]],
                        "relevance": ["type": "number"],
                    ],
                    "required": ["result_index", "keyword_ids"],
                ],
            ],
        ],
        "required": ["nodes", "edges", "result_links"],
    ]

    init(chatClient: OllamaOneShotChatClient = OllamaOneShotChatClient(timeout: 45)) {
        self.chatClient = chatClient
    }

    func generateGraph(systemPrompt: String, userPrompt: String, modelName: String, numCtx: Int) async throws -> String {
        try await chatClient.send(
            systemPrompt: systemPrompt,
            userPrompt: userPrompt,
            modelName: modelName,
            numCtx: numCtx,
            temperature: 0.2,
            responseSchema: Self.responseSchema
        )
    }
}
