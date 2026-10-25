import Foundation

/// A proposed custom trigger, shown for the user to edit/confirm before
/// `ChatTriggerSettingsStore.addCustomTrigger` ever saves it — never saved
/// silently.
nonisolated struct ChatTriggerSuggestion: Equatable, Sendable {
    var phrase: String
    var summary: String
    var instruction: String
}

private struct ChatTriggerSuggestionReply: Decodable {
    let triggerPhrase: String
    let summary: String
    let instruction: String

    enum CodingKeys: String, CodingKey {
        case triggerPhrase = "trigger_phrase"
        case summary, instruction
    }
}

/// Narrow seam for "ask a model to turn a free-text description into a
/// trigger phrase + instruction," so `ChatTriggerRuleSuggester` is testable
/// without a real Ollama server.
nonisolated protocol ChatTriggerRuleSuggestionInferenceClient: Sendable {
    func suggest(systemPrompt: String, userPrompt: String, modelName: String, numCtx: Int) async throws -> String
}

/// Turns "when I say 'formal', make my last message sound more
/// professional" into a short phrase to type plus a one-sentence
/// instruction another model call can follow — the same shape as every
/// built-in trigger's `ChatTriggerAction`, so a custom one runs through
/// `ChatTriggerActionRunner` identically.
nonisolated struct ChatTriggerRuleSuggester {
    private let client: any ChatTriggerRuleSuggestionInferenceClient
    private let modelName: String
    private let numCtx: Int

    init(
        client: any ChatTriggerRuleSuggestionInferenceClient = OllamaChatTriggerRuleSuggestionInferenceClient(),
        modelName: String = "qwen3:8b",
        numCtx: Int = 2048
    ) {
        self.client = client
        self.modelName = modelName
        self.numCtx = numCtx
    }

    /// `nil` means the call failed or returned something unparseable —
    /// `AddChatTriggerSheetView` shows a retry affordance rather than a
    /// blank/garbled suggestion.
    func suggest(description: String) async -> ChatTriggerSuggestion? {
        guard
            let raw = try? await client.suggest(systemPrompt: Self.systemPrompt, userPrompt: description, modelName: modelName, numCtx: numCtx),
            let data = raw.data(using: .utf8),
            let reply = try? JSONDecoder().decode(ChatTriggerSuggestionReply.self, from: data),
            !reply.triggerPhrase.isEmpty, !reply.instruction.isEmpty
        else {
            return nil
        }
        return ChatTriggerSuggestion(phrase: reply.triggerPhrase, summary: reply.summary, instruction: reply.instruction)
    }

    private static let systemPrompt = """
    You help configure a chat command for a macOS app. The person describes, in \
    their own words, what they want to happen when they type something in chat. \
    Turn that into: a short phrase they'd actually type to trigger it (lowercase, \
    2-4 words), a short display name for it, and a one-sentence imperative \
    instruction for another AI model to follow when the trigger fires (it will \
    be given the relevant text and should transform it per this instruction). \
    Reply with JSON only: {"trigger_phrase": "<short phrase>", \
    "summary": "<short display name>", "instruction": "<one-sentence imperative>"}.
    """
}
