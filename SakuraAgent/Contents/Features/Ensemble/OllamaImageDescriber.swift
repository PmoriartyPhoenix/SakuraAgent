import Foundation

/// A vision model describing attached images for the Ensemble panel.
nonisolated protocol ImageDescribing: Sendable {
    func describe(images: [Data], question: String, modelName: String, language: SupportedLanguage) async -> String?
}

/// Sends the images plus the user's question to a vision model through
/// `OllamaOneShotChatClient`. The description it returns becomes part of
/// the web search query and the panel's brief, since search engines only
/// accept text. A failure or timeout just means no description.
nonisolated struct OllamaImageDescriber: ImageDescribing {
    private let client: OllamaOneShotChatClient

    init(client: OllamaOneShotChatClient = OllamaOneShotChatClient(timeout: 180)) {
        self.client = client
    }

    func describe(images: [Data], question: String, modelName: String, language: SupportedLanguage) async -> String? {
        let systemPrompt = """
        You describe images so they can be searched for on the web. In 2-3 sentences say what the \
        image shows, name it if it is recognizable (a plant, landmark, product, ...), and transcribe \
        any clearly visible text. Reply in \(language == .japanese ? "Japanese" : "English").
        """
        return try? await client.send(
            systemPrompt: systemPrompt,
            userPrompt: question.isEmpty ? "What is in this image?" : question,
            modelName: modelName,
            numCtx: 4096,
            temperature: 0.2,
            responseSchema: nil,
            userImages: images
        )
    }
}
