import Foundation

nonisolated enum SearxngWebSearchError: Error, Equatable {
    case invalidQuery
    case requestFailed
}

/// Calls a self-hosted SearXNG instance's JSON search API directly
/// (`<baseURL>/search?q=<query>&format=json`). The response shape was
/// confirmed against SearXNG's own documentation, not assumed — see
/// `Docs/Decisions/Package-Choices.md`. Kept in its own file, separate from
/// `WebSearchCoordinator`'s testable logic, for the same reason as Phase
/// 5's Ollama network clients: a real network call isn't something a unit
/// test can exercise, and splitting it out keeps that fact from dragging
/// down the coordinator's own coverage number.
nonisolated struct SearxngRawWebSearchClient: RawWebSearchClient {
    private let baseURL: URL
    private let urlSession: URLSession

    init(baseURL: URL, timeout: TimeInterval = 10) {
        self.baseURL = baseURL
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        self.urlSession = URLSession(configuration: configuration)
    }

    func search(query: String, maxResults: Int) async throws -> [SearchResult] {
        var components = URLComponents(url: baseURL.appendingPathComponent("search"), resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "format", value: "json"),
        ]
        guard let url = components?.url else {
            throw SearxngWebSearchError.invalidQuery
        }

        let (data, response) = try await urlSession.data(from: url)
        guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
            throw SearxngWebSearchError.requestFailed
        }

        struct RawResponse: Decodable {
            struct RawResult: Decodable {
                let title: String
                let url: String
                let content: String?
            }
            let results: [RawResult]
        }
        let decoded = try JSONDecoder().decode(RawResponse.self, from: data)
        return decoded.results.prefix(maxResults).compactMap { raw in
            guard let resultURL = URL(string: raw.url) else { return nil }
            return SearchResult(title: raw.title, url: resultURL, snippet: raw.content ?? "")
        }
    }
}
