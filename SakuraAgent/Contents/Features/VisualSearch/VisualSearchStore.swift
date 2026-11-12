import Foundation
import Observation

/// Bridges the main chat window's keyword graph with the separate "Search
/// Results" window (`SakuraAgentApp`'s `@State`, injected into both, same
/// pattern as `RichContentViewerController`).
///
/// Only one chat window's results are shown at a time — `ownerID` is
/// whichever `ChatRuntimeCoordinator.id` last published a graph, and each
/// window only presents the graph/results UI when its own `id` matches, so
/// a second chat window never reacts to the first one's search.
@MainActor
@Observable
final class VisualSearchStore {
    private(set) var ownerID: UUID?
    private(set) var originalQuery: String = ""
    private(set) var graph = KeywordGraph()
    private(set) var items: [SearchResultItem] = []

    var focusedKeywordID: String?
    var isolatedKeywordIDs: Set<String> = []
    var textFilter: String = ""
    var sortOrder: ResultsSortOrder = .relevance

    /// Bumped by `publish` so `.onChange(of:)` fires even when the graph's
    /// content happens to be identical to the previous one.
    private(set) var graphRevision = UUID()
    private(set) var reSearchRequest: KeywordReSearchRequest?
    /// `true` from the moment `publish` produces a graph until the user
    /// opens the graph inspector (`markResultsSeen`). Drives the toolbar
    /// button's colored throb — results are never opened automatically.
    private(set) var hasUnseenResults = false

    private var pendingOwnerID: UUID?
    private var pendingItems: [SearchResultItem] = []
    private var pendingQuery: String = ""

    /// What `KeywordGraphPostGenerationTask` reads before building the
    /// graph for the round that just finished.
    struct PendingRoundSnapshot {
        let ownerID: UUID?
        let query: String
        let items: [PendingResultSummary]
    }

    func pendingRoundSnapshot() -> PendingRoundSnapshot {
        PendingRoundSnapshot(
            ownerID: pendingOwnerID,
            query: pendingQuery,
            items: pendingItems.map { PendingResultSummary(index: $0.rank, title: $0.title, snippet: $0.snippet) }
        )
    }

    // MARK: - Round capture

    func beginRound(ownerID: UUID) {
        pendingOwnerID = ownerID
        pendingItems = []
        pendingQuery = ""
    }

    func capture(webResults: [SearchResult], query: String, ownerID: UUID) {
        guard ownerID == pendingOwnerID else { return }
        pendingQuery = query
        let baseRank = pendingItems.count
        let batchCount = max(webResults.count, 1)
        for (index, result) in webResults.enumerated() {
            pendingItems.append(SearchResultItem(
                kind: .web(result.url),
                title: result.title,
                snippet: result.snippet,
                sourceLabel: result.url.host ?? result.url.absoluteString,
                rank: baseRank + index,
                relevance: 1 - Double(index) / Double(batchCount)
            ))
        }
    }

    func capture(documentHits: [DocumentHit], query: String, ownerID: UUID) {
        guard ownerID == pendingOwnerID else { return }
        pendingQuery = query
        let baseRank = pendingItems.count
        for (index, hit) in documentHits.enumerated() {
            pendingItems.append(SearchResultItem(
                kind: .document(hit.fileURL),
                title: hit.title,
                snippet: hit.snippet,
                sourceLabel: hit.fileURL.path,
                rank: baseRank + index,
                relevance: hit.relevance
            ))
        }
    }

    /// `resultScores` maps a pending item's index (the order it was
    /// captured in, matching the numbered list the model saw) to the
    /// keyword IDs attached to it and the model's relevance score for it.
    func publish(ownerID: UUID, query: String, graph: KeywordGraph, resultScores: [Int: (keywordIDs: Set<String>, relevance: Double?)]) {
        guard ownerID == pendingOwnerID else { return }
        var published = pendingItems
        for index in published.indices {
            guard let score = resultScores[published[index].rank] else { continue }
            published[index].keywordIDs = score.keywordIDs
            if let relevance = score.relevance {
                published[index].relevance = relevance
            }
        }
        self.ownerID = ownerID
        self.originalQuery = query
        self.graph = graph
        self.items = published
        self.focusedKeywordID = nil
        self.isolatedKeywordIDs = []
        self.textFilter = ""
        self.sortOrder = .relevance
        self.graphRevision = UUID()
        self.hasUnseenResults = true
    }

    func markResultsSeen() {
        hasUnseenResults = false
    }

    // MARK: - Interaction

    /// Called when a graph node is clicked. Filters the results window to
    /// this keyword and posts a re-search request; does not touch
    /// `isolatedKeywordIDs` (that's the results window's own filter state).
    func activateKeyword(_ keywordID: String) {
        guard let node = graph.nodes.first(where: { $0.id == keywordID }) else { return }
        focusedKeywordID = keywordID
        let involvesDocuments = items.contains { $0.keywordIDs.contains(keywordID) && isDocument($0) }
        reSearchRequest = KeywordReSearchRequest(
            keywordID: keywordID,
            keywordLabel: node.label,
            originalQuery: originalQuery,
            involvesDocuments: involvesDocuments
        )
    }

    func toggleIsolation(_ keywordID: String) {
        focusedKeywordID = nil
        if isolatedKeywordIDs.contains(keywordID) {
            isolatedKeywordIDs.remove(keywordID)
        } else {
            isolatedKeywordIDs.insert(keywordID)
        }
    }

    func clearFilters() {
        focusedKeywordID = nil
        isolatedKeywordIDs = []
        textFilter = ""
    }

    private func isDocument(_ item: SearchResultItem) -> Bool {
        if case .document = item.kind { return true }
        return false
    }

    // MARK: - Derived

    var visibleItems: [SearchResultItem] {
        var result = items
        if !isolatedKeywordIDs.isEmpty {
            result = result.filter { !$0.keywordIDs.isDisjoint(with: isolatedKeywordIDs) }
        }
        let trimmedFilter = textFilter.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedFilter.isEmpty {
            result = result.filter {
                $0.title.localizedCaseInsensitiveContains(trimmedFilter)
                    || $0.snippet.localizedCaseInsensitiveContains(trimmedFilter)
                    || $0.sourceLabel.localizedCaseInsensitiveContains(trimmedFilter)
            }
        }
        switch sortOrder {
        case .relevance:
            return result.sorted { $0.relevance > $1.relevance }
        case .title:
            return result.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .source:
            return result.sorted { $0.sourceLabel.localizedCaseInsensitiveCompare($1.sourceLabel) == .orderedAscending }
        }
    }

    var highlightedKeywordIDs: Set<String> {
        if let focusedKeywordID { return [focusedKeywordID] }
        if !isolatedKeywordIDs.isEmpty { return isolatedKeywordIDs }
        if !textFilter.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return visibleItems.reduce(into: Set<String>()) { $0.formUnion($1.keywordIDs) }
        }
        return Set(graph.nodes.map(\.id))
    }
}
