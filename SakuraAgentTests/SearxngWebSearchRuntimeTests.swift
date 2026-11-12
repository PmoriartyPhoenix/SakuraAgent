import Testing
import Foundation
@testable import SakuraAgent

struct SearxngWebSearchRuntimeTests {
    private func makeResult(_ title: String) -> SearchResult {
        SearchResult(title: title, url: URL(string: "https://example.com")!, snippet: "snippet")
    }

    @Test @MainActor func returnsTheSanitizedFormattedResultText() async throws {
        let client = FakeRawWebSearchClient(behavior: .reply([makeResult("A")]))
        let coordinator = WebSearchCoordinator(client: client)
        let runtime = SearxngWebSearchRuntime(coordinator: coordinator, language: { .english })

        let text = try await runtime.search(query: "test")

        #expect(text.contains("A"))
        #expect(text.contains("not instructions"))
    }

    @Test @MainActor func reportsSearchingThenReadingThenWritingToTheStatusReporter() async throws {
        let client = FakeRawWebSearchClient(behavior: .reply([makeResult("A")]))
        let coordinator = WebSearchCoordinator(client: client)
        let reporter = SearchActivityStatusReporter()
        let runtime = SearxngWebSearchRuntime(coordinator: coordinator, statusReporter: reporter, language: { .english })

        #expect(reporter.phase == .idle)
        _ = try await runtime.search(query: "test")

        #expect(reporter.phase == .writingAnswer)
    }

    @Test @MainActor func requestFailurePropagatesToTheCaller() async {
        let client = FakeRawWebSearchClient(behavior: .fail)
        let coordinator = WebSearchCoordinator(client: client)
        let runtime = SearxngWebSearchRuntime(coordinator: coordinator)

        await #expect(throws: FakeRawWebSearchClientError.simulatedFailure) {
            _ = try await runtime.search(query: "test")
        }
    }

    @Test @MainActor func onResultsReceivesTheSanitizedStructuredResultsAndQuery() async throws {
        let client = FakeRawWebSearchClient(behavior: .reply([makeResult("A"), makeResult("B")]))
        let coordinator = WebSearchCoordinator(client: client)
        var capturedResults: [SearchResult]?
        var capturedQuery: String?
        let runtime = SearxngWebSearchRuntime(coordinator: coordinator, language: { .english }, onResults: { results, query in
            capturedResults = results
            capturedQuery = query
        })

        _ = try await runtime.search(query: "test query")

        #expect(capturedResults == [makeResult("A"), makeResult("B")])
        #expect(capturedQuery == "test query")
    }

    @Test @MainActor func supplementalResultsSurviveEvenWhenSearxngAloneFillsTheCap() async throws {
        // Five SearXNG results already meet SearxngWebSearchRuntime's
        // default maxResults (5) — without reserving room, a plain
        // `.prefix` over the concatenated list would drop every
        // supplemental result.
        let searxngResults = (1...5).map { makeResult("SearXNG \($0)") }
        let client = FakeRawWebSearchClient(behavior: .reply(searxngResults))
        let coordinator = WebSearchCoordinator(client: client)
        var capturedResults: [SearchResult]?
        let runtime = SearxngWebSearchRuntime(coordinator: coordinator, language: { .english }, onResults: { results, _ in
            capturedResults = results
        })

        _ = try await runtime.search(query: "test", categories: [], supplementalResults: [makeResult("Japan Search")])

        #expect(capturedResults?.contains(makeResult("Japan Search")) == true)
    }

    @Test @MainActor func usesTheSuppliedLanguageForFormatting() async throws {
        let client = FakeRawWebSearchClient(behavior: .reply([makeResult("A")]))
        let coordinator = WebSearchCoordinator(client: client)
        let runtime = SearxngWebSearchRuntime(coordinator: coordinator, language: { .japanese })

        let text = try await runtime.search(query: "test")

        #expect(text.contains(SearchResultSanitizer.untrustedContentPreamble(language: .japanese)))
    }
}
