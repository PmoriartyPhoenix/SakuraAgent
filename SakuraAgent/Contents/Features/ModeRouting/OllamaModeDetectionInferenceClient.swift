import Foundation

/// Calls Ollama's `/api/chat` directly for a single, non-streaming,
/// JSON-schema-constrained mode classification — the exact shape
/// `OllamaRouterInferenceClient` already uses for model routing. Kept in
/// its own file, separate from `AssistantModeDetector`'s testable logic —
/// a real network call isn't something a unit test can exercise, and
/// splitting it out keeps that fact from dragging down the detector's own
/// coverage number.
nonisolated struct OllamaModeDetectionInferenceClient: ModeDetectionInferenceClient {
    private let baseURL: URL
    private let urlSession: URLSession

    private static let responseSchema: [String: Any] = [
        "type": "object",
        "properties": [
            "mode": ["type": "string"],
        ],
        "required": ["mode"],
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
            // Same reasoning as `OllamaRouterInferenceClient`: a one-shot
            // classification call has no reason to keep this model resident.
            "keep_alive": 0,
            "options": [
                "temperature": 0,
                "num_ctx": numCtx,
            ],
        ])

        let (data, response) = try await urlSession.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
            throw ModeDetectionError.requestFailed
        }

        struct ChatResponse: Decodable {
            struct Message: Decodable { let content: String }
            let message: Message
        }
        let decoded = try JSONDecoder().decode(ChatResponse.self, from: data)
        return decoded.message.content
    }
}
