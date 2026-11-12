import Testing
import Foundation
@testable import SakuraAgent

struct WebSearchCoordinatorTests {
    private func makeResult(_ title: String) -> SearchResult {
        SearchResult(title: title, url: URL(string: "https://example.com")!, snippet: "snippet")
    }

    @Test func differentCategoriesForTheSameQueryAreNotTreatedAsACacheHit() async throws {
        let client = FakeRawWebSearchClient(behavior: .reply([makeResult("A")]))
        let coordinator = WebSearchCoordinator(client: client)

        _ = try await coordinator.search(query: "test", maxResults: 5, categories: ["news"])
        _ = try await coordinator.search(query: "test", maxResults: 5, categories: ["science"])

        #expect(client.callCount == 2)
    }

    @Test func sameQueryAndCategoriesIsACacheHit() async throws {
        let client = FakeRawWebSearchClient(behavior: .reply([makeResult("A")]))
        let coordinator = WebSearchCoordinator(client: client)

        _ = try await coordinator.search(query: "test", maxResults: 5, categories: ["news"])
        _ = try await coordinator.search(query: "test", maxResults: 5, categories: ["news"])

        #expect(client.callCount == 1)
    }

    @Test func categoriesAreForwardedToTheClient() async throws {
        let client = FakeRawWebSearchClient(behavior: .reply([makeResult("A")]))
        let coordinator = WebSearchCoordinator(client: client)

        _ = try await coordinator.search(query: "test", maxResults: 5, categories: ["news", "science"])

        #expect(client.lastCategories == ["news", "science"])
    }

    @Test func returnsResultsFromTheClient() async throws {
        let client = FakeRawWebSearchClient(behavior: .reply([makeResult("A")]))
        let coordinator = WebSearchCoordinator(client: client)

        let results = try await coordinator.search(query: "test", maxResults: 5)

        #expect(results == [makeResult("A")])
    }

    @Test func repeatedIdenticalQueryWithinTTLIsServedFromCacheNotTheClient() async throws {
        let client = FakeRawWebSearchClient(behavior: .reply([makeResult("A")]))
        let currentTime = MutableTimeBox(1000.0)
        let coordinator = WebSearchCoordinator(client: client, cacheTTLSeconds: 300, now: { currentTime.value })

        _ = try await coordinator.search(query: "test", maxResults: 5)
        currentTime.value += 10
        _ = try await coordinator.search(query: "test", maxResults: 5)

        #expect(client.callCount == 1)
    }

    @Test func queryIsRefetchedOnceTheCacheEntryExpires() async throws {
        let client = FakeRawWebSearchClient(behavior: .reply([makeResult("A")]))
        let currentTime = MutableTimeBox(1000.0)
        let coordinator = WebSearchCoordinator(client: client, cacheTTLSeconds: 300, now: { currentTime.value })

        _ = try await coordinator.search(query: "test", maxResults: 5)
        currentTime.value += 301
        _ = try await coordinator.search(query: "test", maxResults: 5)

        #expect(client.callCount == 2)
    }

    @Test func cacheKeyIgnoresCaseAndSurroundingWhitespace() async throws {
        let client = FakeRawWebSearchClient(behavior: .reply([makeResult("A")]))
        let coordinator = WebSearchCoordinator(client: client)

        _ = try await coordinator.search(query: "Wix Pages", maxResults: 5)
        _ = try await coordinator.search(query: "  wix pages  ", maxResults: 5)

        #expect(client.callCount == 1)
    }

    @Test func exceedingTheRoundLimitThrowsWithoutCallingTheClientAgain() async throws {
        let client = FakeRawWebSearchClient(behavior: .reply([makeResult("A")]))
        let coordinator = WebSearchCoordinator(client: client, maxSearchesPerRound: 2)

        _ = try await coordinator.search(query: "first", maxResults: 5)
        _ = try await coordinator.search(query: "second", maxResults: 5)

        await #expect(throws: WebSearchCoordinatorError.roundLimitExceeded) {
            _ = try await coordinator.search(query: "third", maxResults: 5)
        }
        #expect(client.callCount == 2)
    }

    @Test func beginNewRoundResetsTheLimit() async throws {
        let client = FakeRawWebSearchClient(behavior: .reply([makeResult("A")]))
        let coordinator = WebSearchCoordinator(client: client, maxSearchesPerRound: 1)

        _ = try await coordinator.search(query: "first", maxResults: 5)
        await coordinator.beginNewRound()
        let results = try await coordinator.search(query: "second", maxResults: 5)

        #expect(results == [makeResult("A")])
        #expect(client.callCount == 2)
    }

    @Test func aCacheHitDoesNotCountAgainstTheRoundLimit() async throws {
        let client = FakeRawWebSearchClient(behavior: .reply([makeResult("A")]))
        let coordinator = WebSearchCoordinator(client: client, maxSearchesPerRound: 1)

        _ = try await coordinator.search(query: "same", maxResults: 5)
        // Second call is a cache hit, not a new round-consuming search.
        let results = try await coordinator.search(query: "same", maxResults: 5)

        #expect(results == [makeResult("A")])
        #expect(client.callCount == 1)
    }

    @Test func requestFailurePropagatesToTheCaller() async {
        let client = FakeRawWebSearchClient(behavior: .fail)
        let coordinator = WebSearchCoordinator(client: client)

        await #expect(throws: FakeRawWebSearchClientError.simulatedFailure) {
            _ = try await coordinator.search(query: "test", maxResults: 5)
        }
    }
}
