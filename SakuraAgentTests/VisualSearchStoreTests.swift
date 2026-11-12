import Testing
import Foundation
@testable import SakuraAgent

@MainActor
struct VisualSearchStoreTests {
    private func makeWebResult(_ title: String) -> SearchResult {
        SearchResult(title: title, url: URL(string: "https://example.com/\(title)")!, snippet: "snippet about \(title)")
    }

    private func publishedGraph() -> KeywordGraph {
        KeywordGraph(
            nodes: [KeywordNode(id: "n1", label: "Alpha", relevance: 0.9), KeywordNode(id: "n2", label: "Beta", relevance: 0.4)],
            edges: [KeywordEdge(sourceID: "n1", targetID: "n2", prevalence: 0.5)]
        )
    }

    @Test func captureIgnoredWithoutMatchingBeginRound() {
        let store = VisualSearchStore()
        let ownerID = UUID()
        store.capture(webResults: [makeWebResult("A")], query: "q", ownerID: ownerID)
        let snapshot = store.pendingRoundSnapshot()
        #expect(snapshot.items.isEmpty)
    }

    @Test func publishSetsItemsAndKeywordIDsFromResultScores() {
        let store = VisualSearchStore()
        let ownerID = UUID()
        store.beginRound(ownerID: ownerID)
        store.capture(webResults: [makeWebResult("A"), makeWebResult("B")], query: "the question", ownerID: ownerID)

        store.publish(ownerID: ownerID, query: "the question", graph: publishedGraph(), resultScores: [0: (["n1"], 0.95)])

        #expect(store.ownerID == ownerID)
        #expect(store.originalQuery == "the question")
        #expect(store.items.count == 2)
        #expect(store.items.first { $0.title == "A" }?.keywordIDs == ["n1"])
        #expect(store.items.first { $0.title == "A" }?.relevance == 0.95)
        // Unscored item keeps its rank-based relevance instead of being zeroed out.
        #expect(store.items.first { $0.title == "B" }?.relevance != 0)
    }

    @Test func publishMarksResultsUnseenUntilTheUserOpensThem() {
        let store = VisualSearchStore()
        let ownerID = UUID()
        store.beginRound(ownerID: ownerID)
        store.capture(webResults: [makeWebResult("A")], query: "q", ownerID: ownerID)
        #expect(!store.hasUnseenResults)

        store.publish(ownerID: ownerID, query: "q", graph: publishedGraph(), resultScores: [:])
        #expect(store.hasUnseenResults)

        store.markResultsSeen()
        #expect(!store.hasUnseenResults)
    }

    @Test func publishIgnoredForAStaleOwner() {
        let store = VisualSearchStore()
        let ownerID = UUID()
        store.beginRound(ownerID: ownerID)
        store.capture(webResults: [makeWebResult("A")], query: "q", ownerID: ownerID)

        store.publish(ownerID: UUID(), query: "other", graph: publishedGraph(), resultScores: [:])

        #expect(store.items.isEmpty)
        #expect(store.ownerID == nil)
    }

    @Test func beginRoundClearsPreviouslyPendingItems() {
        let store = VisualSearchStore()
        let ownerID = UUID()
        store.beginRound(ownerID: ownerID)
        store.capture(webResults: [makeWebResult("A")], query: "q", ownerID: ownerID)
        #expect(store.pendingRoundSnapshot().items.count == 1)

        store.beginRound(ownerID: ownerID)
        #expect(store.pendingRoundSnapshot().items.isEmpty)
    }

    @Test func isolatingAKeywordFiltersVisibleItems() {
        let store = VisualSearchStore()
        let ownerID = UUID()
        store.beginRound(ownerID: ownerID)
        store.capture(webResults: [makeWebResult("A"), makeWebResult("B")], query: "q", ownerID: ownerID)
        store.publish(ownerID: ownerID, query: "q", graph: publishedGraph(), resultScores: [0: (["n1"], nil)])

        store.toggleIsolation("n1")

        #expect(store.visibleItems.count == 1)
        #expect(store.visibleItems.first?.title == "A")
    }

    @Test func textFilterMatchesTitleSnippetOrSource() {
        let store = VisualSearchStore()
        let ownerID = UUID()
        store.beginRound(ownerID: ownerID)
        store.capture(webResults: [makeWebResult("Apple"), makeWebResult("Banana")], query: "q", ownerID: ownerID)
        store.publish(ownerID: ownerID, query: "q", graph: KeywordGraph(), resultScores: [:])

        store.textFilter = "apple"

        #expect(store.visibleItems.count == 1)
        #expect(store.visibleItems.first?.title == "Apple")
    }

    @Test func sortOrderByTitleIsAlphabetical() {
        let store = VisualSearchStore()
        let ownerID = UUID()
        store.beginRound(ownerID: ownerID)
        store.capture(webResults: [makeWebResult("Zebra"), makeWebResult("Apple")], query: "q", ownerID: ownerID)
        store.publish(ownerID: ownerID, query: "q", graph: KeywordGraph(), resultScores: [:])

        store.sortOrder = .title

        #expect(store.visibleItems.map(\.title) == ["Apple", "Zebra"])
    }

    @Test func activateKeywordSetsFocusAndPostsAReSearchRequest() {
        let store = VisualSearchStore()
        let ownerID = UUID()
        store.beginRound(ownerID: ownerID)
        store.capture(webResults: [makeWebResult("A")], query: "original", ownerID: ownerID)
        store.publish(ownerID: ownerID, query: "original", graph: publishedGraph(), resultScores: [:])

        store.activateKeyword("n1")

        #expect(store.focusedKeywordID == "n1")
        #expect(store.reSearchRequest?.keywordID == "n1")
        #expect(store.reSearchRequest?.keywordLabel == "Alpha")
        #expect(store.reSearchRequest?.originalQuery == "original")
    }

    @Test func activateKeywordPostsAFreshRequestEachTimeEvenForTheSameKeyword() {
        let store = VisualSearchStore()
        let ownerID = UUID()
        store.beginRound(ownerID: ownerID)
        store.publish(ownerID: ownerID, query: "q", graph: publishedGraph(), resultScores: [:])

        store.activateKeyword("n1")
        let firstRequestID = store.reSearchRequest?.id
        store.activateKeyword("n1")
        let secondRequestID = store.reSearchRequest?.id

        #expect(firstRequestID != secondRequestID)
    }

    @Test func highlightedKeywordIDsFallsBackToAllNodesWithNoFilter() {
        let store = VisualSearchStore()
        let ownerID = UUID()
        store.beginRound(ownerID: ownerID)
        store.publish(ownerID: ownerID, query: "q", graph: publishedGraph(), resultScores: [:])

        #expect(store.highlightedKeywordIDs == ["n1", "n2"])
    }

    @Test func clearFiltersResetsFocusIsolationAndText() {
        let store = VisualSearchStore()
        let ownerID = UUID()
        store.beginRound(ownerID: ownerID)
        store.publish(ownerID: ownerID, query: "q", graph: publishedGraph(), resultScores: [:])
        store.activateKeyword("n1")
        store.toggleIsolation("n2")
        store.textFilter = "something"

        store.clearFilters()

        #expect(store.focusedKeywordID == nil)
        #expect(store.isolatedKeywordIDs.isEmpty)
        #expect(store.textFilter.isEmpty)
    }
}
