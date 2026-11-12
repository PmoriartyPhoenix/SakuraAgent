import Foundation

nonisolated enum JapanSearchError: Error, Equatable {
    case requestFailed
}

/// Calls Japan Search's public item-search API directly
/// (`https://jpsearch.go.jp/api/item/search/jps-cross?keyword=&size=`, no
/// auth required — response shape confirmed against a live call, not
/// assumed). Japan Search is a centralized, national digital database
/// operated by the Japanese government, curating and aggregating the
/// country's historical and cultural assets (library, museum, and archive
/// records) — not a general web index, which is why it's only queried
/// when the resolved category overlaps
/// `SearchCategoryCatalog.japanSearchTriggerCategories` rather than being
/// a plain SearXNG engine. Conforms to `RawWebSearchClient` so it slots
/// into the same `[SearchResult]` shape as SearXNG, but `categories` is
/// ignored — the decision to call this at all already happened upstream
/// in `CategorizedWebSearchToolSource`.
nonisolated struct JapanSearchClient: RawWebSearchClient {
    private static let defaultBaseURL = URL(string: "https://jpsearch.go.jp/api/item/search/jps-cross")!

    private let baseURL: URL
    private let urlSession: URLSession

    init(baseURL: URL = JapanSearchClient.defaultBaseURL, timeout: TimeInterval = 10) {
        self.baseURL = baseURL
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        self.urlSession = URLSession(configuration: configuration)
    }

    func search(query: String, maxResults: Int, categories: Set<String> = []) async throws -> [SearchResult] {
        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "keyword", value: query),
            URLQueryItem(name: "size", value: String(maxResults)),
        ]
        guard let url = components?.url else {
            throw JapanSearchError.requestFailed
        }

        let (data, response) = try await urlSession.data(from: url)
        guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
            throw JapanSearchError.requestFailed
        }
        return try Self.parseResults(from: data, maxResults: maxResults)
    }

    /// Pure mapping, pulled out of `search(query:maxResults:categories:)` so
    /// it's unit-testable against a captured fixture without a real network
    /// call — same reasoning as `SearxngRawWebSearchClient`'s own doc
    /// comment about why raw HTTP clients aren't unit-tested directly.
    static func parseResults(from data: Data, maxResults: Int) throws -> [SearchResult] {
        struct RawResponse: Decodable {
            struct RawItem: Decodable {
                struct Common: Decodable {
                    let title: String?
                    let titleEn: String?
                    let description: String?
                    let linkUrl: String?
                }
                let common: Common
            }
            let list: [RawItem]
        }
        let decoded = try JSONDecoder().decode(RawResponse.self, from: data)
        return decoded.list.prefix(maxResults).compactMap { item -> SearchResult? in
            guard
                let linkString = item.common.linkUrl,
                let linkURL = URL(string: linkString),
                let title = item.common.titleEn ?? item.common.title
            else { return nil }
            let snippet = item.common.description.map(SearchResultSanitizer.stripHTML) ?? ""
            return SearchResult(title: title, url: linkURL, snippet: snippet)
        }
    }
}
