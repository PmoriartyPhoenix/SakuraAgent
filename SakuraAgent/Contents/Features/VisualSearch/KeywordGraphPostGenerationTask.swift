import Foundation
import ManifoldKit

/// Runs after each assistant reply and refreshes the keyword graph, so every
/// chat turn updates it. If this round's searches or panel agents captured
/// anything into `VisualSearchStore`, the graph is built from that; otherwise
/// from the question and the reply itself. The graph on screen is handed to the
/// builder, which keeps it (with updated relevance) for a follow-up and starts
/// fresh for an unrelated question. If the build fails the old graph is
/// cleared rather than left showing the previous question. Always resets the round afterward (via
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
    /// The chat transcript, to find the question this reply answered.
    let getMessages: @Sendable () async -> [ChatMessage]
    /// Resets `WebSearchCoordinator`'s round counter and
    /// `VisualSearchStore`'s pending capture — supplied by
    /// `ChatRuntimeCoordinator` since both are private to it.
    let resetRound: @Sendable () async -> Void

    private static let fallbackModelName = "qwen3:8b"
    /// Same excerpt length `VisualSearchStore` keeps for a panel agent's answer.
    private static let maximumReplyCharacters = 600

    func run(message: ChatMessage, session: ChatSession) async throws {
        let snapshot = await MainActor.run { visualSearchStore.pendingRoundSnapshot() }
        guard snapshot.ownerID == ownerID else {
            await resetRound()
            return
        }

        // Constants (assigned once below) so the main-actor closure that publishes the graph
        // captures values, not mutable variables.
        let query: String
        let items: [PendingResultSummary]
        if snapshot.items.isEmpty {
            // Nothing was searched this turn (a plain chat answer): the exchange itself is the source.
            guard let exchange = await questionAndReply(for: message) else {
                await resetRound()
                return
            }
            query = exchange.question
            items = [PendingResultSummary(index: 0, title: exchange.question, snippet: String(exchange.reply.prefix(Self.maximumReplyCharacters)))]
        } else {
            query = snapshot.query
            items = snapshot.items
        }

        let language = await getCurrentLanguage()
        let modelName = await getAnsweringModelName() ?? Self.fallbackModelName
        let previousKeywords = await MainActor.run { visualSearchStore.currentKeywordLabels(ownerID: ownerID) }
        let result = await builder.buildGraph(query: query, items: items, previousKeywords: previousKeywords, modelName: modelName, language: language)
        await MainActor.run {
            if let result {
                visualSearchStore.publish(ownerID: ownerID, query: query, graph: result.graph, resultScores: result.resultScores)
            } else {
                visualSearchStore.resetGraph(ownerID: ownerID)
            }
        }
        await resetRound()
    }

    /// The user's question that `message` answers, with the reply text; `nil`
    /// when the reply has no visible text or no question precedes it.
    private func questionAndReply(for message: ChatMessage) async -> (question: String, reply: String)? {
        let reply = message.content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard message.role == .assistant, !reply.isEmpty else { return nil }
        let messages = await getMessages()
        guard
            let index = messages.firstIndex(where: { $0.id == message.id }),
            index > 0,
            messages[index - 1].role == .user
        else { return nil }
        let question = messages[index - 1].content.trimmingCharacters(in: .whitespacesAndNewlines)
        return question.isEmpty ? nil : (question, reply)
    }
}
