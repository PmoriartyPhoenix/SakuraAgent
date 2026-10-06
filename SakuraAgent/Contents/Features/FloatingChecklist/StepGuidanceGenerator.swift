import Foundation

/// Raw shape of the guidance model's JSON reply.
private struct GuidanceReply: Decodable {
    let helpText: String
    let suggestedPrompts: [String]

    enum CodingKeys: String, CodingKey {
        case helpText = "help_text"
        case suggestedPrompts = "suggested_prompts"
    }
}

/// Narrow seam for "ask a model to write guidance text, get back raw text"
/// so `StepGuidanceGenerator` is testable without a real Ollama server —
/// same shape as Phase 2's `RouterInferenceClient`, kept as its own
/// protocol (rather than reused) because it's named for what it actually
/// does here.
nonisolated protocol StepGuidanceInferenceClient: Sendable {
    func generateGuidance(systemPrompt: String, userPrompt: String, modelName: String, numCtx: Int) async throws -> String
}

/// Writes help text and suggested prompts for one plan step, in the active
/// language, caching the result and falling back to the step's own title
/// if generation fails (plan: "falls back to the plan's own step text if
/// generation fails"). Mirrors `LocalModelRouter`'s "never throws, always
/// returns something usable" shape.
nonisolated struct StepGuidanceGenerator {
    private let client: any StepGuidanceInferenceClient
    private let cache: ChecklistGuidanceCacheStore
    private let modelName: String
    private let numCtx: Int

    init(
        client: any StepGuidanceInferenceClient = OllamaStepGuidanceInferenceClient(),
        cache: ChecklistGuidanceCacheStore = ChecklistGuidanceCacheStore(),
        modelName: String = "qwen3:8b",
        numCtx: Int = 4096
    ) {
        self.client = client
        self.cache = cache
        self.modelName = modelName
        self.numCtx = numCtx
    }

    /// Returns cached guidance if any exists for this plan/step/language;
    /// otherwise generates it, caches the result, and returns it.
    func guidance(for step: WebsitePlanStep, sectionTitle: String, planID: String, language: SupportedLanguage) async -> ChecklistItemGuidance {
        if let cached = cache.cachedGuidance(planID: planID, stepID: step.id, language: language) {
            return cached
        }

        let generated = await generate(for: step, sectionTitle: sectionTitle, language: language)
        cache.setGuidance(generated, planID: planID, stepID: step.id, language: language)
        return generated
    }

    private func generate(for step: WebsitePlanStep, sectionTitle: String, language: SupportedLanguage) async -> ChecklistItemGuidance {
        let systemPrompt = Self.buildSystemPrompt(language: language)
        let userPrompt = Self.buildUserPrompt(sectionTitle: sectionTitle, step: step, language: language)

        guard
            let raw = try? await client.generateGuidance(systemPrompt: systemPrompt, userPrompt: userPrompt, modelName: modelName, numCtx: numCtx),
            let data = raw.data(using: .utf8),
            let reply = try? JSONDecoder().decode(GuidanceReply.self, from: data),
            !reply.helpText.isEmpty
        else {
            return Self.fallbackGuidance(for: step)
        }

        return ChecklistItemGuidance(helpText: reply.helpText, suggestedPrompts: reply.suggestedPrompts)
    }

    static func fallbackGuidance(for step: WebsitePlanStep) -> ChecklistItemGuidance {
        ChecklistItemGuidance(helpText: step.title, suggestedPrompts: [])
    }

    static func buildSystemPrompt(language: SupportedLanguage) -> String {
        switch language {
        case .english:
            return """
            Write short, plain-language guidance for one step of a Wix website-building \
            plan. Reply with JSON only: {"help_text": "<1-2 sentences on what to do and \
            where to look on the Wix page>", "suggested_prompts": ["<1 to 3 short prompts \
            the user could tap, such as \\"Explain this step\\", \\"I'm stuck\\", \\"Show \
            me an example\\">"]}.
            """
        case .japanese:
            return """
            Wixのウェブサイト作成プランの、ある一つの手順について、短くやさしい言葉で\
            ガイダンスを書いてください。JSONのみで返答してください: \
            {"help_text": "<やるべきことと、Wixのページのどこを見ればよいかを1〜2文で>", \
            "suggested_prompts": ["<ユーザーがタップできる短いプロンプトを1〜3個、例: \
            \\"この手順を説明して\\"、\\"わからない\\"、\\"例を見せて\\">"]}.
            """
        }
    }

    static func buildUserPrompt(sectionTitle: String, step: WebsitePlanStep, language: SupportedLanguage) -> String {
        switch language {
        case .english: return "Section: \(sectionTitle). Step: \(step.title)."
        case .japanese: return "セクション: \(sectionTitle)。手順: \(step.title)。"
        }
    }
}
