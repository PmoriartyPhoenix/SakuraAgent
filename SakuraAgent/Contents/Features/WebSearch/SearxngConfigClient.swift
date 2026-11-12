import Foundation

nonisolated enum SearxngConfigError: Error, Equatable {
    case requestFailed
}

/// Calls a self-hosted SearXNG instance's read-only `/config` endpoint to
/// list the engines and categories it actually has configured — the engine
/// list varies per instance (unlike `SearchCategoryCatalog`'s fixed
/// category taxonomy), so Settings' "Search Engines List" popover fetches
/// this live instead of guessing from a hardcoded list.
nonisolated struct SearxngConfigClient: Sendable {
    struct EngineInfo: Decodable, Equatable, Sendable {
        let name: String
        let categories: [String]
        let enabled: Bool
    }

    struct Config: Decodable, Equatable, Sendable {
        let categories: [String]
        let engines: [EngineInfo]
    }

    private let transport: any SearxngTransport

    init(transport: any SearxngTransport) {
        self.transport = transport
    }

    func fetchConfig() async throws -> Config {
        let (data, statusCode) = try await transport.get(path: "/config", queryItems: [])
        guard (200...299).contains(statusCode) else {
            throw SearxngConfigError.requestFailed
        }
        return try JSONDecoder().decode(Config.self, from: data)
    }
}
