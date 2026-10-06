import Foundation

/// Narrow seam for "ask a model a free-form question, get back raw text" —
/// no JSON-schema constraint, unlike `StepGuidanceInferenceClient`, since
/// the reply here is shown to the user as-is.
nonisolated protocol QuickAskInferenceClient: Sendable {
    func answerQuestion(systemPrompt: String, userPrompt: String, modelName: String, numCtx: Int) async throws -> String
}

/// Answers a suggested prompt or a free-form quick-ask question about the
/// current plan step, for the floating checklist's compact response area
/// (plan: "Clicking a suggested prompt sends it to the assistant with the
/// step as context... Quick-ask text field... for free-form questions
/// about the current step"). Reuses `WixGuidanceSession`'s step-aware
/// system prompt (Phase 4) rather than building a second one.
nonisolated struct ChecklistQuickAskResponder {
    private let client: any QuickAskInferenceClient
    private let modelName: String
    private let numCtx: Int

    init(
        client: any QuickAskInferenceClient = OllamaQuickAskInferenceClient(),
        modelName: String = "qwen3:8b",
        numCtx: Int = 4096
    ) {
        self.client = client
        self.modelName = modelName
        self.numCtx = numCtx
    }

    func answer(question: String, activeStep: WebsitePlanStep, language: SupportedLanguage) async -> String {
        let systemPrompt = WixGuidanceSession.systemPrompt(language: language, activeStep: activeStep)
        guard
            let reply = try? await client.answerQuestion(systemPrompt: systemPrompt, userPrompt: question, modelName: modelName, numCtx: numCtx),
            !reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            return Self.fallbackAnswer(language: language)
        }
        return reply
    }

    static func fallbackAnswer(language: SupportedLanguage) -> String {
        switch language {
        case .english: return "Sorry, I couldn't get an answer just now. Please try again."
        case .japanese: return "申し訳ありませんが、今は答えを取得できませんでした。もう一度お試しください。"
        }
    }
}
