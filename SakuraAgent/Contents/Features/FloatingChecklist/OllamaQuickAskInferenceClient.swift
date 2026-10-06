import Foundation

/// Calls Ollama through the shared `OllamaOneShotChatClient` with no JSON
/// schema — the reply is shown to the user as free-form text. Kept in its
/// own file, separate from `ChecklistQuickAskResponder`'s testable logic,
/// for the same reason as `OllamaStepGuidanceInferenceClient`: a real
/// network call isn't something a unit test can exercise.
nonisolated struct OllamaQuickAskInferenceClient: QuickAskInferenceClient {
    private let chatClient: OllamaOneShotChatClient

    init(chatClient: OllamaOneShotChatClient = OllamaOneShotChatClient()) {
        self.chatClient = chatClient
    }

    func answerQuestion(systemPrompt: String, userPrompt: String, modelName: String, numCtx: Int) async throws -> String {
        try await chatClient.send(
            systemPrompt: systemPrompt,
            userPrompt: userPrompt,
            modelName: modelName,
            numCtx: numCtx,
            temperature: 0.7,
            responseSchema: nil
        )
    }
}
