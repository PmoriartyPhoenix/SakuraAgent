import Foundation

/// A cloud vision model describing attached images, used only when no
/// local vision model is installed and the mode allows cloud.
nonisolated struct CloudImageDescriber: ImageDescribing {
    let service: ConnectorService
    let keys: any ConnectorKeyProviding
    let transport: any CloudHTTPTransport

    init(service: ConnectorService, keys: any ConnectorKeyProviding = ConnectorKeyStore(), transport: any CloudHTTPTransport = URLSessionCloudHTTPTransport()) {
        self.service = service
        self.keys = keys
        self.transport = transport
    }

    func describe(images: [Data], question: String, modelName: String, language: SupportedLanguage) async -> String? {
        guard let apiKey = keys.apiKey(for: service), let client = CloudChatClientFactory.client(for: service, apiKey: apiKey, transport: transport) else { return nil }
        let systemPrompt = """
        You describe images so they can be searched for on the web. In 2-3 sentences say what the \
        image shows, name it if it is recognizable (a plant, landmark, product, ...), and transcribe \
        any clearly visible text. Reply in \(language == .japanese ? "Japanese" : "English").
        """
        return try? await client.send(CloudChatRequest(
            systemPrompt: systemPrompt,
            userPrompt: question.isEmpty ? "What is in this image?" : question,
            modelName: modelName,
            images: images
        ))
    }
}
