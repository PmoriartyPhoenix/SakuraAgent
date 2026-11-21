import Foundation

nonisolated struct KeywordNode: Identifiable, Equatable, Sendable {
    let id: String
    let label: String
    let relevance: Double
    /// How widely the term appears across the round's results and agent
    /// answers (0...1, 1 = the most-mentioned term). Drives node size.
    var prevalence: Double = 0

    /// 0...1 blend of the model's centrality score and prevalence.
    var sizeScore: Double { 0.5 * relevance + 0.5 * prevalence }
}

nonisolated struct KeywordEdge: Equatable, Sendable {
    let sourceID: String
    let targetID: String
    let prevalence: Double
}

nonisolated struct KeywordGraph: Equatable, Sendable {
    var nodes: [KeywordNode] = []
    var edges: [KeywordEdge] = []
}

nonisolated enum SearchResultKind: Equatable, Sendable {
    case web(URL)
    case document(URL)
    /// An Ensemble panel agent's answer (model name, math solver, image reader).
    case agent(String)
}

/// One row in the Search Results window. `relevance` starts as a rank- or
/// Spotlight-derived estimate (set by whichever capture produced the item)
/// and is overwritten by the LLM's per-result score once
/// `VisualSearchStore.publish(graph:resultScores:)` runs.
nonisolated struct SearchResultItem: Identifiable, Equatable, Sendable {
    let id = UUID()
    let kind: SearchResultKind
    let title: String
    let snippet: String
    let sourceLabel: String
    var keywordIDs: Set<String> = []
    let rank: Int
    var relevance: Double
}

/// One pending item's title/snippet, keyed by its `rank`, handed to
/// `KeywordGraphBuilder` as the numbered list the model sees.
nonisolated struct PendingResultSummary: Equatable, Sendable {
    let index: Int
    let title: String
    let snippet: String
}

/// One source (a website, a document, or an Ensemble agent) in the
/// References panel, ranked by how prevalent the terms it supplied are.
nonisolated struct ReferenceSummary: Identifiable, Equatable, Sendable {
    let source: String
    let kind: SearchResultKind
    let resultCount: Int
    /// Sum of the prevalence of every keyword this source's results mention.
    let prevalence: Double

    var id: String { source }
}

nonisolated enum ResultsSortOrder: Equatable, Sendable {
    case relevance
    case title
    case source
}

/// Posted by `VisualSearchStore.activateKeyword(_:)` when a graph node is
/// clicked. Carries a fresh `id` per post (`RichContentItem`'s pattern) so
/// `MainChatWindowView`'s `.onChange` fires even for the same keyword
/// clicked twice in a row.
nonisolated struct KeywordReSearchRequest: Identifiable, Equatable, Sendable {
    let id = UUID()
    let keywordID: String
    let keywordLabel: String
    let originalQuery: String
    let involvesDocuments: Bool

    /// Model-facing text (not UI-facing), so this follows
    /// `SearchResultSanitizer`'s EN/JA switch convention rather than
    /// `String(localized:)`.
    func prompt(language: SupportedLanguage) -> String {
        switch language {
        case .english:
            if involvesDocuments {
                return "Search my documents again, focused on \"\(keywordLabel)\", in the context of \"\(originalQuery)\". Look for new angles and related passages."
            }
            return "Search again, focused on \"\(keywordLabel)\", in the context of \"\(originalQuery)\". Look for new angles and related ideas."
        case .japanese:
            if involvesDocuments {
                return "「\(originalQuery)」という文脈の中で、「\(keywordLabel)」に焦点を当てて、もう一度自分のドキュメントを検索してください。新しい切り口や関連する箇所を探してください。"
            }
            return "「\(originalQuery)」という文脈の中で、「\(keywordLabel)」に焦点を当てて、もう一度検索してください。新しい切り口や関連するアイデアを探してください。"
        }
    }
}
