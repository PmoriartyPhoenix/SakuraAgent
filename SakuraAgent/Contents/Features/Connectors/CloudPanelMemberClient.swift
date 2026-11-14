import Foundation

/// A cloud model answering as an Ensemble panel member. Reads its key from
/// the Keychain only for the duration of the call.
nonisolated struct CloudPanelMemberClient: PanelMemberClient {
    let service: ConnectorService
    let modelName: String
    let keys: any ConnectorKeyProviding
    let transport: any CloudHTTPTransport

    init(service: ConnectorService, modelName: String, keys: any ConnectorKeyProviding = ConnectorKeyStore(), transport: any CloudHTTPTransport = URLSessionCloudHTTPTransport()) {
        self.service = service
        self.modelName = modelName
        self.keys = keys
        self.transport = transport
    }

    /// `modelName` here is ignored in favor of the configured one — the
    /// panel passes the local model's name to every member, but a cloud
    /// member always uses its own configured model.
    func answer(question: String, modelName _: String, language: SupportedLanguage) async -> String? {
        guard let apiKey = keys.apiKey(for: service), let client = CloudChatClientFactory.client(for: service, apiKey: apiKey, transport: transport) else { return nil }
        let systemPrompt = """
        You are one member of a panel answering the same question. Answer accurately in under \
        150 words, and say plainly if you are unsure. Reply in \(language == .japanese ? "Japanese" : "English").
        """
        return try? await client.send(CloudChatRequest(systemPrompt: systemPrompt, userPrompt: question, modelName: modelName))
    }
}
