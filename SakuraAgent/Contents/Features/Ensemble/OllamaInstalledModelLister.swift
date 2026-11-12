import Foundation

nonisolated protocol InstalledModelListing: Sendable {
    func installedModels() async -> [InstalledModel]
}

/// Lists installed models with their sizes from Ollama's `/api/tags`.
/// Returns an empty list on any failure — the panel then just has no
/// members and the turn proceeds as a normal send.
nonisolated struct OllamaInstalledModelLister: InstalledModelListing {
    private let baseURL: URL
    private let urlSession: URLSession

    init(baseURL: URL = OllamaServerSettingsStore().baseURL, timeout: TimeInterval = 5) {
        self.baseURL = baseURL
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        self.urlSession = URLSession(configuration: configuration)
    }

    func installedModels() async -> [InstalledModel] {
        guard let (data, response) = try? await urlSession.data(from: baseURL.appendingPathComponent("api/tags")),
              let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode)
        else { return [] }
        return Self.parse(data)
    }

    static func parse(_ data: Data) -> [InstalledModel] {
        struct TagsResponse: Decodable {
            struct Entry: Decodable { let name: String; let size: Int64 }
            let models: [Entry]
        }
        guard let decoded = try? JSONDecoder().decode(TagsResponse.self, from: data) else { return [] }
        return decoded.models.map { InstalledModel(name: $0.name, sizeBytes: $0.size) }
    }
}
