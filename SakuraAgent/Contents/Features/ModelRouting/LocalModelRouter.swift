import Foundation

/// What the router (or a fallback) decided for one question.
nonisolated struct RouterDecision: Equatable, Sendable {
    let modelName: String
    let reason: String
    /// Flags time-sensitive, product-specific, or unfamiliar topics for the
    /// Phase 6 web-search fallback. Always `false` on a fallback decision —
    /// a router that didn't run has no basis to flag anything.
    let needsWeb: Bool
}

/// Raw shape of the router model's JSON reply, decoded then translated into
/// a `RouterDecision` (kept separate so `RouterDecision` never needs to carry
/// a `CodingKeys` enum just for the wire's `needs_web` snake_case).
private struct RouterReply: Decodable {
    let model: String
    let reason: String
    let needsWeb: Bool

    enum CodingKeys: String, CodingKey {
        case model, reason
        case needsWeb = "needs_web"
    }
}

nonisolated enum RouterInferenceError: Error, Equatable {
    case requestFailed
}

/// Narrow seam for "ask a model a classification question, get back raw
/// text" so `LocalModelRouter` is testable without a real Ollama server.
nonisolated protocol RouterInferenceClient: Sendable {
    func classify(systemPrompt: String, userPrompt: String, modelName: String, numCtx: Int) async throws -> String
}

/// Calls Ollama's `/api/chat` directly (not through ManifoldKit's
/// `OllamaBackend`, which is built for streaming chat sessions with a loaded
/// model) for a single, non-streaming, JSON-schema-constrained classification
/// call — exactly what routing needs and no more.
nonisolated struct OllamaRouterInferenceClient: RouterInferenceClient {
    private let baseURL: URL
    private let urlSession: URLSession

    /// The JSON Schema Ollama's `format` field constrains the reply to —
    /// matches `RouterReply`'s shape exactly, so a schema-conformant reply
    /// always decodes.
    private static let responseSchema: [String: Any] = [
        "type": "object",
        "properties": [
            "model": ["type": "string"],
            "reason": ["type": "string"],
            "needs_web": ["type": "boolean"],
        ],
        "required": ["model", "reason", "needs_web"],
    ]

    init(baseURL: URL = URL(string: "http://localhost:11434")!, timeout: TimeInterval = 10) {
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

/// Picks which installed model should answer a question by asking a router
/// model for a constrained-JSON decision, falling back to the mode's default
/// model on any failure (invalid JSON, unknown model, request failure/timeout)
/// — the router never blocks an answer, it only informs which model gives it.
nonisolated struct LocalModelRouter {
    private let client: any RouterInferenceClient
    private let catalog: ModelCapabilityCatalog
    private let routerModelName: String
    private let numCtx: Int

    init(
        client: any RouterInferenceClient = OllamaRouterInferenceClient(),
        catalog: ModelCapabilityCatalog,
        routerModelName: String = "qwen3:8b",
        numCtx: Int = 4096
    ) {
        self.client = client
        self.catalog = catalog
        self.routerModelName = routerModelName
        self.numCtx = numCtx
    }

    /// `mode`/`language` are plain strings for now (Phase 4's `AssistantMode`
    /// and Phase 3's language detection don't exist yet) — real types thread
    /// through once those phases land, same pattern as Phase 1's hardcoded
    /// English strings awaiting Phase 3 localization.
    func route(
        question: String,
        mode: String,
        language: String,
        installedModelNames: [String],
        fallbackModelName: String
    ) async -> RouterDecision {
        let systemPrompt = Self.buildSystemPrompt(catalog: catalog, mode: mode, language: language)
        let rawReply: String
        do {
            rawReply = try await client.classify(
                systemPrompt: systemPrompt,
                userPrompt: question,
                modelName: routerModelName,
                numCtx: numCtx
            )
        } catch {
            return RouterDecision(modelName: fallbackModelName, reason: "Router request failed; using the mode default.", needsWeb: false)
        }

        guard
            let data = rawReply.data(using: .utf8),
            let reply = try? JSONDecoder().decode(RouterReply.self, from: data)
        else {
            return RouterDecision(modelName: fallbackModelName, reason: "Router reply wasn't valid JSON; using the mode default.", needsWeb: false)
        }

        guard installedModelNames.contains(reply.model) else {
            return RouterDecision(modelName: fallbackModelName, reason: "Router chose \"\(reply.model)\", which isn't installed; using the mode default.", needsWeb: reply.needsWeb)
        }

        return RouterDecision(modelName: reply.model, reason: reply.reason, needsWeb: reply.needsWeb)
    }

    static func buildSystemPrompt(catalog: ModelCapabilityCatalog, mode: String, language: String) -> String {
        """
        You are a routing assistant for a local chat app. Mode: \(mode). Language: \(language).
        Choose the best installed model for the user's question from this list:
        \(catalog.promptDescription)
        Reply with JSON only: {"model": "<name>", "reason": "<short reason>", "needs_web": <true|false>}.
        Set needs_web to true only for time-sensitive, product-specific, or unfamiliar topics.
        """
    }
}
