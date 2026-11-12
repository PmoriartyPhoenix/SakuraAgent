import Foundation
import ManifoldKit

/// Conforms to ManifoldKit's own `WebSearchRuntime` port rather than a
/// hand-rolled provider protocol (see `Docs/Decisions/Package-Choices.md`).
/// `CategorizedWebSearchToolSource` (not ManifoldKit's built-in
/// `WebSearchToolSource`, which this app no longer installs) is what
/// actually drives `search(query:categories:supplementalResults:)`.
///
/// `@MainActor` is required by the protocol (`WebSearchRuntime: AnyObject,
/// Sendable`, confined to the main actor); Swift hops automatically
/// regardless of which isolation domain calls `search(query:)`.
@MainActor
final class SearxngWebSearchRuntime: WebSearchRuntime {
    private let coordinator: WebSearchCoordinator
    private let sanitizer: SearchResultSanitizer
    private let maxResults: Int
    private let statusReporter: SearchActivityStatusReporter?
    private let language: @MainActor () -> SupportedLanguage
    /// Hands the sanitized, structured results to `VisualSearchStore` —
    /// everything past `SearchResultSanitizer.sanitize` was previously
    /// discarded once folded into the text `search(query:)` returns.
    private let onResults: (@MainActor ([SearchResult], String) -> Void)?

    init(
        coordinator: WebSearchCoordinator,
        sanitizer: SearchResultSanitizer = SearchResultSanitizer(),
        maxResults: Int = 5,
        statusReporter: SearchActivityStatusReporter? = nil,
        language: @escaping @MainActor () -> SupportedLanguage = { .english },
        onResults: (@MainActor ([SearchResult], String) -> Void)? = nil
    ) {
        self.coordinator = coordinator
        self.sanitizer = sanitizer
        self.maxResults = maxResults
        self.statusReporter = statusReporter
        self.language = language
        self.onResults = onResults
    }

    /// Satisfies `WebSearchRuntime` for ManifoldKit's built-in tool (now
    /// unused — `CategorizedWebSearchToolSource` calls `search(query:
    /// categories:supplementalResults:)` directly instead — but kept so
    /// this type still conforms, and so `configure(webSearchRuntime:)`
    /// stays meaningful if a caller ever wants the plain one-category-less
    /// behavior.
    func search(query: String) async throws -> String {
        try await search(query: query, categories: [], supplementalResults: [])
    }

    /// `categories` are what `CategoryResolutionPolicy` resolved for this
    /// call. `supplementalResults` are extra results
    /// `CategorizedWebSearchToolSource` already fetched itself (Japan
    /// Search) — merged in before sanitizing/formatting so they appear in
    /// the same numbered list and are captured into `VisualSearchStore`
    /// like any other result.
    func search(query: String, categories: Set<String>, supplementalResults: [SearchResult]) async throws -> String {
        let activeLanguage = language()
        statusReporter?.reportSearching(query: query)

        let searxngResults = try await coordinator.search(query: query, maxResults: maxResults, categories: categories)
        // `sanitizer.sanitize` caps the combined list to `maxResults` via a
        // plain `.prefix` — without reserving room here, SearXNG's own
        // results (concatenated first) fill that cap whenever there are
        // enough of them, and every supplemental result is silently
        // dropped. Reserving up to half the budget guarantees Japan Search
        // actually shows up instead of only ever appearing when SearXNG
        // itself came up short.
        let reservedForSupplemental = min(supplementalResults.count, maxResults / 2)
        let trimmedSearxngResults = searxngResults.prefix(max(maxResults - reservedForSupplemental, 0))
        let results = Array(trimmedSearxngResults) + Array(supplementalResults.prefix(reservedForSupplemental))

        let siteNames = results.map { $0.url.host ?? $0.url.absoluteString }
        statusReporter?.reportReadingResults(siteNames: siteNames)

        let sanitized = sanitizer.sanitize(results)
        onResults?(sanitized, query)
        // "Writing the answer" stays displayed past this point — the model
        // generates its reply *after* this call returns, outside this
        // runtime's visibility. Collapsing to the quiet "Searched the
        // web..." + sources line (plan: "after the reply it collapses...")
        // is whatever observes that generation finishing (Phase 8), via
        // `statusReporter.reportCollapsed(sources:)`, not this method.
        statusReporter?.reportWritingAnswer()

        return sanitizer.formatForModel(sanitized, language: activeLanguage)
    }
}
