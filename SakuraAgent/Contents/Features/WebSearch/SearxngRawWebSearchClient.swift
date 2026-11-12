import Foundation

nonisolated enum SearxngWebSearchError: Error, Equatable {
    case requestFailed
}

/// Calls the app's private SearXNG instance's JSON search API directly
/// (`/search?q=<query>&format=json`), over whatever `SearxngTransport` the
/// caller provides — in production, `UnixSocketHTTPTransport` talking to the
/// app's own child-process instance. The response shape was confirmed
/// against SearXNG's own documentation, not assumed — see
/// `Docs/Decisions/Package-Choices.md`. Kept in its own file, separate from
/// `WebSearchCoordinator`'s testable logic, for the same reason as Phase
/// 5's Ollama network clients: a real network call isn't something a unit
/// test can exercise, and splitting it out keeps that fact from dragging
/// down the coordinator's own coverage number.
nonisolated struct SearxngRawWebSearchClient: RawWebSearchClient {
    private let transport: any SearxngTransport
    /// The `WebSearchSettingsStore.selectedEngines` checkbox list, sent as
    /// SearXNG's `engines` parameter. Empty means no override — the
    /// instance's own default engine set applies.
    private let engines: Set<String>

    init(transport: any SearxngTransport, engines: Set<String> = []) {
        self.transport = transport
        self.engines = engines
    }

    func search(query: String, maxResults: Int, categories: Set<String> = []) async throws -> [SearchResult] {
        var queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "format", value: "json"),
        ]
        // An explicit engine list is the finer-grained override: SearXNG
        // ANDs `engines=`/`categories=` together, and an engine chosen
        // outside the requested category would silently zero out the
        // results, so `engines` wins outright rather than combining.
        if !engines.isEmpty {
            queryItems.append(URLQueryItem(name: "engines", value: engines.sorted().joined(separator: ",")))
        } else if !categories.isEmpty {
            queryItems.append(URLQueryItem(name: "categories", value: categories.sorted().joined(separator: ",")))
        }

        let (data, statusCode) = try await transport.get(path: "/search", queryItems: queryItems)
        guard (200...299).contains(statusCode) else {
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
