import Foundation

/// The fixed, one-word intent taxonomy the router step classifies a prompt
/// into (plan: "for example CODING, GENERAL, CREATIVE"). Deliberately a
/// small closed set, not `ModelCapabilityCatalog`'s open strength tags —
/// this is Phase 11's narrower, non-catalog-driven shape by design.
nonisolated enum ChatIntent: String, CaseIterable, Sendable {
    case coding = "CODING"
    case general = "GENERAL"
    case creative = "CREATIVE"
}

nonisolated enum OllamaChatManagerError: Error, Equatable {
    case requestFailed
    case decodingFailed
}

/// Either shape Ollama's `keep_alive` field accepts: a bare second count or
/// a duration string (`"5m"`). Kept as its own type rather than `Any` so the
/// two call sites below stay exactly as literal as the plan specifies
/// (`0` for the router step, `"5m"` for the answer step).
nonisolated enum OllamaKeepAlive: Sendable, Equatable {
    case seconds(Int)
    case duration(String)

    var jsonValue: Any {
        switch self {
        case .seconds(let value): return value
        case .duration(let value): return value
        }
    }
}

nonisolated private struct OllamaChatMessage: Decodable {
    let content: String
}

nonisolated private struct OllamaChatResponse: Decodable {
    let message: OllamaChatMessage
}

nonisolated private struct OllamaStreamChunk: Decodable {
    let message: OllamaChatMessage
    let done: Bool
}

/// Standalone two-step routing chat manager, talking to Ollama's HTTP API
/// directly with no ManifoldKit dependency (plan's Phase 11). A fast router
/// model classifies the prompt's intent with `keep_alive: 0` so it unloads
/// immediately; a larger model then answers with `keep_alive: "5m"` so it
/// stays resident for the rest of an active session.
///
/// **Not wired into the shipped app's chat path** — see
/// `Docs/Decisions/Phase11-OllamaChatManager.md` for why: it exists exactly
/// as the plan asked for (a reusable, self-contained utility), without
/// replacing or running alongside Phase 2's `LocalModelRouter`/Phase 8's
/// `ChatRuntimeCoordinator`, which already cover this app's real routing and
/// residency needs with strictly more capability.
actor OllamaChatManager {
    private let transport: any OllamaHTTPTransport
    private let baseURL: URL
    private let routerModelName: String
    private let routingTable: [ChatIntent: String]
    private let fallbackAnswerModelName: String

    init(
        transport: any OllamaHTTPTransport = URLSessionOllamaHTTPTransport(),
        baseURL: URL = URL(string: "http://localhost:11434")!,
        routerModelName: String = "llama3.2:1b",
        routingTable: [ChatIntent: String] = [
            .coding: "qwen2.5-coder:7b",
            .general: "qwen3:8b",
            .creative: "qwen3:8b",
        ],
        fallbackAnswerModelName: String = "qwen3:8b"
    ) {
        self.transport = transport
        self.baseURL = baseURL
        self.routerModelName = routerModelName
        self.routingTable = routingTable
        self.fallbackAnswerModelName = fallbackAnswerModelName
    }

    /// Non-streaming convenience: classify, then answer, returning the full
    /// reply text.
    func respond(to prompt: String) async throws -> String {
        let intent = await classifyIntent(for: prompt)
        let modelName = routingTable[intent] ?? fallbackAnswerModelName
        return try await answer(prompt: prompt, modelName: modelName)
    }

    /// Streaming option: classify, then answer, yielding incremental content
    /// as Ollama's NDJSON chunks arrive.
    func streamResponse(to prompt: String) async -> AsyncThrowingStream<String, Error> {
        let intent = await classifyIntent(for: prompt)
        let modelName = routingTable[intent] ?? fallbackAnswerModelName
        return streamAnswer(prompt: prompt, modelName: modelName)
    }

    // MARK: - Routing step

    /// Never throws — a failed request, a non-2xx response, undecodable
    /// JSON, or an unrecognized classification word all fall back to
    /// `.general` rather than failing the whole request (plan: "mirrors
    /// `LocalModelRouter`'s never blocks an answer rule").
    private func classifyIntent(for prompt: String) async -> ChatIntent {
        let request = Self.buildRequest(
            baseURL: baseURL,
            modelName: routerModelName,
            systemPrompt: Self.routerSystemPrompt,
            userPrompt: prompt,
            keepAlive: .seconds(0),
            stream: false
        )
        guard
            let (data, response) = try? await transport.data(for: request),
            let httpResponse = response as? HTTPURLResponse,
            (200...299).contains(httpResponse.statusCode),
            let decoded = try? JSONDecoder().decode(OllamaChatResponse.self, from: data)
        else {
            return .general
        }
        return Self.parseIntent(from: decoded.message.content)
    }

    /// Defensive parsing (plan: "trim whitespace, normalize case,
    /// reject/fall back on anything unrecognized rather than trusting free
    /// text") — a router model replying with extra words, lowercase, or
    /// stray punctuation still resolves sensibly instead of always falling
    /// back.
    static func parseIntent(from rawReply: String) -> ChatIntent {
        let normalized = rawReply
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        return ChatIntent(rawValue: normalized) ?? .general
    }

    private static let routerSystemPrompt = """
    Classify the user's message into exactly one word: CODING, GENERAL, or CREATIVE. \
    Reply with that single word only, nothing else.
    """

    // MARK: - Answer step

    /// Unlike the routing step, failures here are surfaced as typed errors
    /// rather than silently swallowed (plan: "surface request/decoding
    /// failures as typed errors rather than silently returning an empty
    /// string") — the routing step has a safe fallback to fail open to;
    /// the answer step does not, since there's nothing left to fall back to.
    private func answer(prompt: String, modelName: String) async throws -> String {
        let request = Self.buildRequest(
            baseURL: baseURL,
            modelName: modelName,
            systemPrompt: nil,
            userPrompt: prompt,
            keepAlive: .duration("5m"),
            stream: false
        )
        let (data, response) = try await transport.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
            throw OllamaChatManagerError.requestFailed
        }
        guard let decoded = try? JSONDecoder().decode(OllamaChatResponse.self, from: data) else {
            throw OllamaChatManagerError.decodingFailed
        }
        return decoded.message.content
    }

    private func streamAnswer(prompt: String, modelName: String) -> AsyncThrowingStream<String, Error> {
        let request = Self.buildRequest(
            baseURL: baseURL,
            modelName: modelName,
            systemPrompt: nil,
            userPrompt: prompt,
            keepAlive: .duration("5m"),
            stream: true
        )
        let lines = transport.streamLines(for: request)
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    for try await lineData in lines {
                        let chunk = try JSONDecoder().decode(OllamaStreamChunk.self, from: lineData)
                        if !chunk.message.content.isEmpty {
                            continuation.yield(chunk.message.content)
                        }
                        if chunk.done {
                            break
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: - Request building

    static func buildRequest(
        baseURL: URL,
        modelName: String,
        systemPrompt: String?,
        userPrompt: String,
        keepAlive: OllamaKeepAlive,
        stream: Bool
    ) -> URLRequest {
        var messages: [[String: String]] = []
        if let systemPrompt {
            messages.append(["role": "system", "content": systemPrompt])
        }
        messages.append(["role": "user", "content": userPrompt])

        var request = URLRequest(url: baseURL.appendingPathComponent("api/chat"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: [
            "model": modelName,
            "messages": messages,
            "stream": stream,
            "keep_alive": keepAlive.jsonValue,
        ])
        return request
    }
}
