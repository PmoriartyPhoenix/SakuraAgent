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
        Match the question's subject matter to each model's listed strengths — a model is only
        the right choice if one of its strengths fits the question. Favor a specialist strength
        (for example "reasoning" for math/logic, "code" for programming) over a general-purpose
        model whenever the question clearly falls in that specialist's area, even if the question
        is short or simply phrased. Only choose a "smallFast" model when the question has no
        domain-specific strength to match (trivial greetings, tiny lookups) — short phrasing alone
        is not a reason to pick it.
        Reply with JSON only: {"model": "<name>", "reason": "<short reason>", "needs_web": <true|false>}.
        Set needs_web to true only for time-sensitive, product-specific, or unfamiliar topics.
        """
    }
}
