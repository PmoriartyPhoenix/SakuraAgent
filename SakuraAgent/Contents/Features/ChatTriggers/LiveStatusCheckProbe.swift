import Foundation

/// The real `StatusCheckProbing`: asks the local Ollama, each cloud provider,
/// the internet and the app's search engine. Every request has a short timeout
/// so one dead service can't stall the whole check.
nonisolated struct LiveStatusCheckProbe: StatusCheckProbing {
    /// Apple's own connectivity-test page — tiny, always up, and not a
    /// third party the user hasn't already trusted by owning a Mac.
    private static let internetTestURL = URL(string: "https://captive.apple.com")!

    private let ollamaBaseURL: URL
    private let keys: any ConnectorKeyProviding
    private let searchSocketPath: String
    private let urlSession: URLSession

    init(
        ollamaBaseURL: URL = OllamaServerSettingsStore().baseURL,
        keys: any ConnectorKeyProviding = ConnectorKeyStore(),
        searchSocketPath: String = SearxngPaths().socketURL.path,
        timeout: TimeInterval = 5
    ) {
        self.ollamaBaseURL = ollamaBaseURL
        self.keys = keys
        self.searchSocketPath = searchSocketPath
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        self.urlSession = URLSession(configuration: configuration)
    }

    func installedLocalModels() async -> [String]? {
        await modelNames(atPath: "api/tags")
    }

    /// `/api/ps` lists the models Ollama currently holds in memory.
    func loadedLocalModels() async -> [String]? {
        await modelNames(atPath: "api/ps")
    }

    func cloudModelCount(for service: ConnectorService) async throws -> Int {
        guard let apiKey = keys.apiKey(for: service),
              let client = CloudChatClientFactory.client(for: service, apiKey: apiKey, transport: URLSessionCloudHTTPTransport(timeout: 10))
        else { throw CloudChatError.requestFailed(statusCode: 401, message: "No API key stored") }
        return try await client.availableModelNames().count
    }

    func isInternetReachable() async -> Bool {
        guard let (_, response) = try? await urlSession.data(from: Self.internetTestURL),
              let httpResponse = response as? HTTPURLResponse
        else { return false }
        return (200...399).contains(httpResponse.statusCode)
    }

    func searchEngineResponds() async -> Bool {
        let transport = UnixSocketHTTPTransport(socketPath: searchSocketPath, timeout: 3)
        guard let result = try? await transport.get(path: "/healthz", queryItems: []) else { return false }
        return (200...299).contains(result.statusCode)
    }

    /// Both `/api/tags` and `/api/ps` answer `{"models": [{"name": ...}]}`.
    private func modelNames(atPath path: String) async -> [String]? {
        guard let (data, response) = try? await urlSession.data(from: ollamaBaseURL.appendingPathComponent(path)),
              let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode)
        else { return nil }
        return Self.parseModelNames(data)
    }

    static func parseModelNames(_ data: Data) -> [String]? {
        struct Reply: Decodable {
            struct Entry: Decodable { let name: String }
            let models: [Entry]
        }
        return (try? JSONDecoder().decode(Reply.self, from: data))?.models.map(\.name)
    }
}
