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

    @Test @MainActor func usesTheSuppliedLanguageForFormatting() async throws {
        let client = FakeRawWebSearchClient(behavior: .reply([makeResult("A")]))
        let coordinator = WebSearchCoordinator(client: client)
        let runtime = SearxngWebSearchRuntime(coordinator: coordinator, language: { .japanese })

        let text = try await runtime.search(query: "test")

        #expect(text.contains(SearchResultSanitizer.untrustedContentPreamble(language: .japanese)))
    }
}
