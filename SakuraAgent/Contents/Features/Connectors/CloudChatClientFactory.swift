import Foundation

/// Builds the right client for a provider. Returns `nil` for `.local`.
nonisolated enum CloudChatClientFactory {
    typealias Client = CloudOneShotChatSending & CloudModelListing

    static func client(for service: ConnectorService, apiKey: SecureString, transport: any CloudHTTPTransport = URLSessionCloudHTTPTransport()) -> (any Client)? {
        switch service {
        case .local: return nil
        case .anthropic: return AnthropicOneShotChatClient(apiKey: apiKey, transport: transport)
        case .openAI, .kimi:
            guard let baseURL = service.baseURL else { return nil }
            return OpenAICompatibleOneShotChatClient(apiKey: apiKey, baseURL: baseURL, transport: transport)
        case .gemini: return GeminiOneShotChatClient(apiKey: apiKey, transport: transport)
        }
    }
}
