import Foundation

nonisolated enum OllamaOneShotChatError: Error, Equatable {
    case requestFailed
}

/// Sends one non-streaming `/api/chat` request to Ollama and returns the
/// raw reply content — the shape every one-shot (non-conversational) call
/// in this app needs: Phase 5's step-guidance generator and quick-ask
/// responder. Each caller supplies its own optional JSON-schema `format`
/// and temperature; this just owns the `URLSession`/`URLRequest` plumbing
/// once rather than each caller repeating it.
///
/// Phase 2's `OllamaRouterInferenceClient` predates this and isn't
/// retrofitted to use it — refactoring already-shipped, tested Phase 2
/// code for a Phase 5 convenience wasn't worth the risk; see
/// `Docs/Decisions/Phase5-Floating-Checklist.md`.
nonisolated struct OllamaOneShotChatClient: Sendable {
    private let baseURL: URL
    private let urlSession: URLSession

    /// `urlProtocolClasses` lets tests answer requests with a stub `URLProtocol` instead of a
    /// real Ollama server; production leaves it empty and uses the normal network stack.
    init(baseURL: URL = OllamaServerSettingsStore().baseURL, timeout: TimeInterval = 20, urlProtocolClasses: [AnyClass] = []) {
        self.baseURL = baseURL
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        if !urlProtocolClasses.isEmpty {
            configuration.protocolClasses = urlProtocolClasses
        }
        self.urlSession = URLSession(configuration: configuration)
    }

    func send(
        systemPrompt: String,
        userPrompt: String,
        modelName: String,
        numCtx: Int,
        temperature: Double,
        responseSchema: [String: Any]?,
        userImages: [Data] = []
    ) async throws -> String {
        let url = baseURL.appendingPathComponent("api/chat")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        var userMessage: [String: Any] = ["role": "user", "content": userPrompt]
        if !userImages.isEmpty {
            // Ollama's multimodal input: base64 image bytes on the message.
            userMessage["images"] = userImages.map { $0.base64EncodedString() }
        }
        var body: [String: Any] = [
            "model": modelName,
            "messages": [
                ["role": "system", "content": systemPrompt],
                userMessage,
            ],
            "stream": false,
            "think": false,
            "options": ["temperature": temperature, "num_ctx": numCtx],
        ]
        if let responseSchema {
            body["format"] = responseSchema
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await urlSession.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
            throw OllamaOneShotChatError.requestFailed
        }

        struct ChatResponse: Decodable {
            struct Message: Decodable { let content: String }
            let message: Message
        }
        let decoded = try JSONDecoder().decode(ChatResponse.self, from: data)
        return decoded.message.content
    }
}
