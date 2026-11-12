import Foundation
import ManifoldKit

/// Runs after each assistant reply: if this round's web/document searches
/// captured anything into `VisualSearchStore`, builds the keyword graph for
/// it and publishes it. Always resets the round afterward (via
/// `resetRound`, which also clears `WebSearchCoordinator`'s per-round
/// search cap — see the round-limit bug this closes) whether or not a
/// graph was actually built, so a reply with no searches still leaves the
/// next round able to search.
nonisolated struct KeywordGraphPostGenerationTask: PostGenerationTask {
    let ownerID: UUID
    let visualSearchStore: VisualSearchStore
    let builder: KeywordGraphBuilder
    let getCurrentLanguage: @Sendable () async -> SupportedLanguage
    let getAnsweringModelName: @Sendable () async -> String?
    /// Resets `WebSearchCoordinator`'s round counter and
    /// `VisualSearchStore`'s pending capture — supplied by
    /// `ChatRuntimeCoordinator` since both are private to it.
    let resetRound: @Sendable () async -> Void

    private static let fallbackModelName = "qwen3:8b"

    func run(message: ChatMessage, session: ChatSession) async throws {
        let snapshot = await MainActor.run { visualSearchStore.pendingRoundSnapshot() }
        guard snapshot.ownerID == ownerID, !snapshot.items.isEmpty else {
            await resetRound()
            return
        }
        let language = await getCurrentLanguage()
        let modelName = await getAnsweringModelName() ?? Self.fallbackModelName
        if let result = await builder.buildGraph(query: snapshot.query, items: snapshot.items, modelName: modelName, language: language) {
            await MainActor.run {
                visualSearchStore.publish(ownerID: ownerID, query: snapshot.query, graph: result.graph, resultScores: result.resultScores)
            }
        }
        await resetRound()
    }
}
