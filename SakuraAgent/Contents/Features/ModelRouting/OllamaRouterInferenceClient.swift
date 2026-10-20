import Foundation

/// Calls Ollama's `/api/chat` directly (not through ManifoldKit's
/// `OllamaBackend`, which is built for streaming chat sessions with a loaded
/// model) for a single, non-streaming, JSON-schema-constrained classification
/// call — exactly what routing needs and no more.
nonisolated struct OllamaRouterInferenceClient: RouterInferenceClient {
    private let baseURL: URL
    private let urlSession: URLSession

    /// The JSON Schema Ollama's `format` field constrains the reply to —
    /// matches `LocalModelRouter`'s private `RouterReply` shape exactly, so a
    /// schema-conformant reply always decodes.
    private static let responseSchema: [String: Any] = [
        "type": "object",
        "properties": [
            "model": ["type": "string"],
            "reason": ["type": "string"],
            "needs_web": ["type": "boolean"],
        ],
        "required": ["model", "reason", "needs_web"],
    ]

    init(baseURL: URL = OllamaServerSettingsStore().baseURL, timeout: TimeInterval = 10) {
        self.baseURL = baseURL
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        self.urlSession = URLSession(configuration: configuration)
    }

    func classify(systemPrompt: String, userPrompt: String, modelName: String, numCtx: Int) async throws -> String {
        let url = baseURL.appendingPathComponent("api/chat")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": modelName,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": userPrompt],
            ],
            "stream": false,
            "think": false,
            "format": Self.responseSchema,
            // Explicit per Phase 9's performance finding: this one-shot
            // classification call has no reason to keep the router model
            // resident, and leaving `keep_alive` unset relies on whatever
            // Ollama's configured default happens to be (observed as an
            // immediate-eviction default on this install, but Ollama's own
            // documented default is 5 minutes elsewhere) — explicit `0`
            // makes the intent correct regardless of server config.
            "keep_alive": 0,
            "options": [
                "temperature": 0,
                // Explicit per plan's "Router context settings" note: Ollama's
                // server-side default (OLLAMA_CONTEXT_LENGTH, typically 2048)
                // silently truncates a prompt rather than erroring.
                "num_ctx": numCtx,
            ],
        ])

        let (data, response) = try await urlSession.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
            throw RouterInferenceError.requestFailed
        }

        struct ChatResponse: Decodable {
            struct Message: Decodable { let content: String }
            let message: Message
        }
        let decoded = try JSONDecoder().decode(ChatResponse.self, from: data)
        return decoded.message.content
    }
}
