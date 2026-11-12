import Foundation

/// A panel member answering the question through `OllamaOneShotChatClient`.
/// The timeout is generous because a call may wait in Ollama's queue for
/// another model to finish or for its own model to load; a timeout simply
/// means this member contributes nothing.
nonisolated struct OllamaPanelMemberClient: PanelMemberClient {
    private let client: OllamaOneShotChatClient

    init(client: OllamaOneShotChatClient = OllamaOneShotChatClient(timeout: 120)) {
        self.client = client
    }

    func answer(question: String, modelName: String, language: SupportedLanguage) async -> String? {
        let systemPrompt = """
        You are one member of a panel answering the same question. Answer accurately in under \
        150 words, and say plainly if you are unsure. Reply in \(language == .japanese ? "Japanese" : "English").
        """
        return try? await client.send(
            systemPrompt: systemPrompt,
            userPrompt: question,
            modelName: modelName,
            numCtx: 4096,
            temperature: 0.3,
            responseSchema: nil
        )
    }
}
