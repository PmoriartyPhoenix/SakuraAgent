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

    /// The maps agent's latest places and the question that found them.
    /// `mapRevision` changes on every `presentMap`, which the chat window
    /// watches to open the map window.
    private(set) var mapPlaces: [MapPlace] = []
    private(set) var mapQuery: String = ""
    private(set) var mapOwnerID: UUID?
    private(set) var mapRevision: UUID?

    /// Every panel agent's note for the latest turn, for the supporting-
    /// documentation panel (math proof, dictionary source, ...).
    private(set) var supportingNotes: [EnsembleAgentNote] = []

    /// The most recent answer that came with a worked-out explanation (a math
    /// proof, a dictionary source). Kept across turns, so a follow-up like
    /// "how do you do that?" still has something to show.
    private(set) var latestWorkedOutNote: EnsembleAgentNote?
    /// The panel the chat last asked to open, and whose window asked.
    private(set) var panelRequest: SupportPanelRequest?
    private(set) var panelRequestOwnerID: UUID?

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

    /// Adds the Ensemble panel agents' answers to the round so the keyword
    /// graph covers every agent, not just the web search. Web notes are
    /// skipped: their individual results are already captured by the search.
    func capture(agentNotes: [EnsembleAgentNote], query: String, ownerID: UUID) {
        guard ownerID == pendingOwnerID else { return }
        if pendingQuery.isEmpty { pendingQuery = query }
        for note in agentNotes where note.kind != .web {
            let text = note.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            pendingItems.append(SearchResultItem(
                kind: .agent(note.title),
                title: note.title,
                snippet: String(text.prefix(600)),
                sourceLabel: note.title,
                rank: pendingItems.count,
                relevance: 0.5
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

    /// The labels of the graph this window last published, handed to the
    /// graph builder so it can tell a follow-up from a new topic. Empty when
    /// the on-screen graph belongs to another window or there is none.
    func currentKeywordLabels(ownerID: UUID) -> [String] {
        guard ownerID == self.ownerID else { return [] }
        return graph.nodes.map(\.label)
    }

    /// Clears the graph and its results (a new topic whose graph could not be
    /// built), so the previous question's graph never lingers under the new
    /// one. Bumps `graphRevision` so the open graph view redraws empty.
    func resetGraph(ownerID: UUID) {
        guard ownerID == pendingOwnerID || ownerID == self.ownerID else { return }
        originalQuery = ""
        graph = KeywordGraph()
        items = []
        clearFilters()
        graphRevision = UUID()
        hasUnseenResults = false
    }

    /// Whether there is a keyword graph to show (drives its toolbar button).
    var hasGraph: Bool { !graph.nodes.isEmpty }

    /// Whether there is any supporting documentation to show: references,
    /// a worked-out answer, or links (drives its toolbar button).
    var hasSupportingInformation: Bool {
        !items.isEmpty || latestWorkedOutNote != nil
    }

    /// Whether `panel` has anything to show — lights its toolbar button.
    func isAvailable(_ panel: SupportPanel) -> Bool {
        switch panel {
        case .map: !mapPlaces.isEmpty
        case .links: !items.isEmpty
        case .graph: hasGraph
        case .math: latestWorkedOutNote != nil
        case .folders: true
        // The guide's state lives in the plan controller, not here; its button is always on in Website Helper.
        case .guide: false
        }
    }

    /// The chat deciding the user's request calls for `panel`.
    func requestPanel(_ panel: SupportPanel, ownerID: UUID) {
        panelRequestOwnerID = ownerID
        panelRequest = SupportPanelRequest(panel: panel)
    }

    func recordSupport(ownerID: UUID, notes: [EnsembleAgentNote]) {
        guard ownerID == pendingOwnerID || ownerID == self.ownerID else { return }
        supportingNotes = notes
        if let workedOut = notes.first(where: { $0.detail != nil }) {
            // A new problem starts with nothing revealed; a follow-up on the same one keeps its progress.
            if workedOut.restatedProblem != latestWorkedOutNote?.restatedProblem { revealedStepCount = 0 }
            latestWorkedOutNote = workedOut
        }
    }

    /// How many of the latest walkthrough's steps the chat has explained so far.
    private(set) var revealedStepCount = 0

    /// Reveals steps up to the highest "Step N" the chat's reply has reached.
    func updateRevealedSteps(fromReply reply: String) {
        guard let note = latestWorkedOutNote, !note.walkthroughSteps.isEmpty else { return }
        let reached = Self.highestStepNumber(in: reply)
        revealedStepCount = min(max(revealedStepCount, reached), note.walkthroughSteps.count)
    }

    /// The largest N in any "Step N" (case-insensitive) of `reply`, or 0.
    static func highestStepNumber(in reply: String) -> Int {
        guard let pattern = try? Regex(#"(?i)step\s*(\d+)"#) else { return 0 }
        return reply.matches(of: pattern)
            .compactMap { $0.output[1].substring.flatMap { Int($0) } }
            .max() ?? 0
    }

    /// Every web link behind the current results, in prevalence order of
    /// their source, without duplicates.
    var linkList: [(title: String, url: URL)] {
        let order = Dictionary(uniqueKeysWithValues: rankedReferences.enumerated().map { ($1.source, $0) })
        var seen: Set<URL> = []
        return items
            .sorted { (order[$0.sourceLabel] ?? .max, -$0.relevance) < (order[$1.sourceLabel] ?? .max, -$1.relevance) }
            .compactMap { item -> (String, URL)? in
                guard case .web(let url) = item.kind, seen.insert(url).inserted else { return nil }
                return (item.title, url)
            }
    }

    func presentMap(ownerID: UUID, query: String, places: [MapPlace]) {
        guard !places.isEmpty else { return }
        mapOwnerID = ownerID
        mapQuery = query
        mapPlaces = places
        mapRevision = UUID()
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

    /// Every source behind the current results, most prevalent first (ties
    /// broken by result count, then name). A source's prevalence is the
    /// summed prevalence of the keywords its results mention — the same
    /// measure that sizes the graph's nodes.
    var rankedReferences: [ReferenceSummary] {
        let prevalenceByKeyword = Dictionary(uniqueKeysWithValues: graph.nodes.map { ($0.id, $0.prevalence) })
        var grouped: [String: (kind: SearchResultKind, count: Int, prevalence: Double)] = [:]
        for item in items {
            let itemPrevalence = item.keywordIDs.reduce(0.0) { $0 + (prevalenceByKeyword[$1] ?? 0) }
            let existing = grouped[item.sourceLabel] ?? (item.kind, 0, 0)
            grouped[item.sourceLabel] = (existing.kind, existing.count + 1, existing.prevalence + itemPrevalence)
        }
        return grouped
            .map { ReferenceSummary(source: $0.key, kind: $0.value.kind, resultCount: $0.value.count, prevalence: $0.value.prevalence) }
            .sorted {
                if $0.prevalence != $1.prevalence { return $0.prevalence > $1.prevalence }
                if $0.resultCount != $1.resultCount { return $0.resultCount > $1.resultCount }
                return $0.source.localizedCaseInsensitiveCompare($1.source) == .orderedAscending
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
