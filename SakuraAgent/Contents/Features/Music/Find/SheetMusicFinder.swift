import Foundation

/// What a find produced: ranked results, the sources' own search pages, and whether web search was unavailable.
nonisolated struct SheetMusicFindOutcome: Equatable, Sendable {
    var results: [SheetMusicResult]
    /// Source search pages the user can open in the browser (Mutopia's own search, for example).
    var sourcePages: [URL]
    /// True when web search could not run (for example SearXNG is not started). The user can still
    /// open a file from disk or scan a page.
    var webSearchUnavailable: Bool
}

/// Runs a sheet-music find: the sources' own pages first, then web search as the fallback.
/// Web search is injected so this logic is testable without SearXNG.
nonisolated struct SheetMusicFinder: Sendable {
    typealias WebSearch = @Sendable (_ query: String, _ maxResults: Int) async throws -> [SearchResult]

    private let webSearch: WebSearch
    private let sanitizer: SearchResultSanitizer
    private let maxResults: Int

    init(webSearch: @escaping WebSearch, sanitizer: SearchResultSanitizer = SearchResultSanitizer(maxResults: 10), maxResults: Int = 10) {
        self.webSearch = webSearch
        self.sanitizer = sanitizer
        self.maxResults = maxResults
    }

    func find(_ request: SheetMusicSearchRequest) async -> SheetMusicFindOutcome {
        let sourcePages = SheetMusicQueryBuilder.sourceSearchURLs(for: request).map(\.url)
        var collected: [SearchResult] = []
        var failures = 0
        let queries = SheetMusicQueryBuilder.webQueries(for: request)
        for query in queries {
            do {
                collected += try await webSearch(query, maxResults)
            } catch {
                failures += 1
            }
        }
        // Remove repeats (the same page found by two queries) before the usual cleanup of text.
        var seen = Set<URL>()
        let unique = collected.filter { seen.insert($0.url).inserted }
        let results = sanitizer.sanitize(unique).map(SheetMusicResult.init(searchResult:))
        return SheetMusicFindOutcome(
            results: SheetMusicResultRanker.ranked(results),
            sourcePages: sourcePages,
            webSearchUnavailable: !queries.isEmpty && failures == queries.count
        )
    }
}
