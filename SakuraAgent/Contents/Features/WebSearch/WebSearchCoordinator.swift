import Foundation

nonisolated enum WebSearchCoordinatorError: Error, Equatable {
    /// More than `maxSearchesPerRound` calls were made without an
    /// intervening `beginNewRound()` (plan: "at most 2 search rounds per
    /// question").
    case roundLimitExceeded
}

/// Narrow seam for "run a raw web search" so `WebSearchCoordinator` is
/// testable without a real SearXNG instance.
nonisolated protocol RawWebSearchClient: Sendable {
    /// `categories` is per-call (the model's choice varies search to
    /// search), unlike `engines` which is fixed per client instance from
    /// `WebSearchSettingsStore`. Empty means no category restriction.
    func search(query: String, maxResults: Int, categories: Set<String>) async throws -> [SearchResult]
}

/// Sits in front of a `RawWebSearchClient`: a short-lived cache of recent
/// queries (plan: "short-lived cache of recent queries") and a per-round
/// search cap (plan: "at most 2 search rounds per question"). An `actor`
/// rather than `@MainActor` since search calls arrive from
/// `WebSearchToolSource.resolve`, which is `nonisolated` — search has no
/// reason to be confined to the main actor.
actor WebSearchCoordinator {
    private let client: any RawWebSearchClient
    private let cacheTTLSeconds: Double
    private let maxSearchesPerRound: Int
    private let now: @Sendable () -> Double

    private var cache: [String: (results: [SearchResult], cachedAt: Double)] = [:]
    private var searchCountInCurrentRound = 0

    init(
        client: any RawWebSearchClient,
        cacheTTLSeconds: Double = 300,
        maxSearchesPerRound: Int = 2,
        now: @escaping @Sendable () -> Double = { Date().timeIntervalSinceReferenceDate }
    ) {
        self.client = client
        self.cacheTTLSeconds = cacheTTLSeconds
        self.maxSearchesPerRound = maxSearchesPerRound
        self.now = now
    }

    /// Call once per user question/turn, before any `search(query:)` calls
    /// for it, to reset the per-round cap.
    func beginNewRound() {
        searchCountInCurrentRound = 0
    }

    func search(query: String, maxResults: Int, categories: Set<String> = []) async throws -> [SearchResult] {
        // Categories are part of the cache key — the same text searched
        // under a different category is a different request, not a hit.
        let key = [query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()]
            + categories.sorted()
        let cacheKey = key.joined(separator: "\u{1}")

        if let cached = cache[cacheKey], now() - cached.cachedAt < cacheTTLSeconds {
            return cached.results
        }

        guard searchCountInCurrentRound < maxSearchesPerRound else {
            throw WebSearchCoordinatorError.roundLimitExceeded
        }
        searchCountInCurrentRound += 1

        let results = try await client.search(query: query, maxResults: maxResults, categories: categories)
        cache[cacheKey] = (results, now())
        return results
    }
}
