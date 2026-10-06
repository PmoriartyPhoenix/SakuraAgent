import Foundation
import ManifoldKit

/// Conforms to ManifoldKit's own `WebSearchRuntime` port rather than a
/// hand-rolled provider protocol (see `Docs/Decisions/Package-Choices.md`)
/// — installing this via `chatViewModel.configure(webSearchRuntime:)`,
/// together with `WebSearchToolSource`, is all trigger 1 ("the model...
/// calls a `search_web` tool") needs; that tool-calling loop is already
/// built upstream.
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

    init(
        coordinator: WebSearchCoordinator,
        sanitizer: SearchResultSanitizer = SearchResultSanitizer(),
        maxResults: Int = 5,
        statusReporter: SearchActivityStatusReporter? = nil,
        language: @escaping @MainActor () -> SupportedLanguage = { .english }
    ) {
        self.coordinator = coordinator
        self.sanitizer = sanitizer
        self.maxResults = maxResults
        self.statusReporter = statusReporter
        self.language = language
    }

    func search(query: String) async throws -> String {
        let activeLanguage = language()
        statusReporter?.reportSearching(query: query)

        let results = try await coordinator.search(query: query, maxResults: maxResults)

        let siteNames = results.map { $0.url.host ?? $0.url.absoluteString }
        statusReporter?.reportReadingResults(siteNames: siteNames)

        let sanitized = sanitizer.sanitize(results)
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
