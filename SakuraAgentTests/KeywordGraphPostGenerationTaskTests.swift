import Testing
import Foundation
import ManifoldKit
@testable import SakuraAgent

@MainActor
struct KeywordGraphPostGenerationTaskTests {
    private let singleNodeReply = #"{"nodes": [{"id": "n1", "label": "Cherry", "relevance": 0.9}], "edges": [], "result_links": []}"#

    /// A task wired to `store`, with a transcript of one question and its reply.
    private func makeTask(
        store: VisualSearchStore,
        ownerID: UUID,
        client: any KeywordGraphInferenceClient,
        transcript: [ChatMessage]
    ) -> KeywordGraphPostGenerationTask {
        KeywordGraphPostGenerationTask(
            ownerID: ownerID,
            visualSearchStore: store,
            builder: KeywordGraphBuilder(client: client),
            getCurrentLanguage: { .english },
            getAnsweringModelName: { "m" },
            getMessages: { transcript },
            resetRound: { await MainActor.run { store.beginRound(ownerID: ownerID) } }
        )
    }

    private func makeExchange(question: String, reply: String) -> (transcript: [ChatMessage], reply: ChatMessage) {
        let sessionID = UUID()
        let userMessage = ChatMessage(role: .user, content: question, sessionID: sessionID)
        let replyMessage = ChatMessage(role: .assistant, content: reply, sessionID: sessionID)
        return ([userMessage, replyMessage], replyMessage)
    }

    @Test func aReplyWithNoSearchResultsStillUpdatesTheGraphFromTheExchange() async throws {
        let store = VisualSearchStore()
        let ownerID = UUID()
        store.beginRound(ownerID: ownerID)
        let exchange = makeExchange(question: "when do cherry trees bloom?", reply: "In early spring.")
        let client = RecordingKeywordGraphInferenceClient(replyJSON: singleNodeReply)
        let task = makeTask(store: store, ownerID: ownerID, client: client, transcript: exchange.transcript)

        try await task.run(message: exchange.reply, session: ChatSession())

        #expect(store.graph.nodes.map(\.label) == ["Cherry"])
        #expect(store.originalQuery == "when do cherry trees bloom?")
        #expect(client.userPrompts.first?.contains("In early spring.") == true)
    }

    @Test func theNextChatBuildsAgainstTheGraphAlreadyOnScreen() async throws {
        let store = VisualSearchStore()
        let ownerID = UUID()
        store.beginRound(ownerID: ownerID)
        store.publish(ownerID: ownerID, query: "first", graph: KeywordGraph(nodes: [KeywordNode(id: "n1", label: "Sakura", relevance: 0.9)]), resultScores: [:])
        store.beginRound(ownerID: ownerID)
        let exchange = makeExchange(question: "and in Kyoto?", reply: "Mid-April.")
        let client = RecordingKeywordGraphInferenceClient(replyJSON: singleNodeReply)
        let task = makeTask(store: store, ownerID: ownerID, client: client, transcript: exchange.transcript)

        try await task.run(message: exchange.reply, session: ChatSession())

        #expect(client.userPrompts.first?.contains("Sakura") == true)
        #expect(store.graph.nodes.map(\.label) == ["Cherry"])
    }

    @Test func aFailedBuildClearsTheStaleGraphInsteadOfKeepingIt() async throws {
        let store = VisualSearchStore()
        let ownerID = UUID()
        store.beginRound(ownerID: ownerID)
        store.publish(ownerID: ownerID, query: "first", graph: KeywordGraph(nodes: [KeywordNode(id: "n1", label: "Sakura", relevance: 0.9)]), resultScores: [:])
        store.beginRound(ownerID: ownerID)
        let exchange = makeExchange(question: "something else", reply: "An answer.")
        let task = makeTask(store: store, ownerID: ownerID, client: FakeKeywordGraphInferenceClient(behavior: .fail), transcript: exchange.transcript)

        try await task.run(message: exchange.reply, session: ChatSession())

        #expect(store.hasGraph == false)
    }

    @Test func aReplyWithNoQuestionBeforeItLeavesTheGraphAlone() async throws {
        let store = VisualSearchStore()
        let ownerID = UUID()
        store.beginRound(ownerID: ownerID)
        store.publish(ownerID: ownerID, query: "first", graph: KeywordGraph(nodes: [KeywordNode(id: "n1", label: "Sakura", relevance: 0.9)]), resultScores: [:])
        store.beginRound(ownerID: ownerID)
        let orphanReply = ChatMessage(role: .assistant, content: "Hello", sessionID: UUID())
        let task = makeTask(store: store, ownerID: ownerID, client: FakeKeywordGraphInferenceClient(behavior: .fail), transcript: [orphanReply])

        try await task.run(message: orphanReply, session: ChatSession())

        #expect(store.graph.nodes.map(\.label) == ["Sakura"])
    }

    @Test func capturedSearchResultsAreUsedInsteadOfTheReplyFallback() async throws {
        let store = VisualSearchStore()
        let ownerID = UUID()
        store.beginRound(ownerID: ownerID)
        store.capture(webResults: [SearchResult(title: "Bloom dates", url: URL(string: "https://example.com/a")!, snippet: "Peak bloom")], query: "bloom", ownerID: ownerID)
        let exchange = makeExchange(question: "bloom", reply: "The reply text")
        let client = RecordingKeywordGraphInferenceClient(replyJSON: singleNodeReply)
        let task = makeTask(store: store, ownerID: ownerID, client: client, transcript: exchange.transcript)

        try await task.run(message: exchange.reply, session: ChatSession())

        #expect(client.userPrompts.first?.contains("Bloom dates") == true)
        #expect(client.userPrompts.first?.contains("The reply text") == false)
    }
}
