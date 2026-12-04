import Testing
import Foundation
@testable import SakuraAgent

struct KeywordGraphBuilderTests {
    private func makeItems(_ count: Int) -> [PendingResultSummary] {
        (0..<count).map { PendingResultSummary(index: $0, title: "Title \($0)", snippet: "Snippet \($0)") }
    }

    @Test func validReplyDecodesIntoAGraph() async {
        let reply = #"""
        {"nodes": [{"id": "n1", "label": "Swift", "relevance": 0.9}, {"id": "n2", "label": "Concurrency", "relevance": 0.6}],
        "edges": [{"source": "n1", "target": "n2", "prevalence": 0.7}],
        "result_links": [{"result_index": 1, "keyword_ids": ["n1"], "relevance": 0.8}]}
        """#
        let builder = KeywordGraphBuilder(client: FakeKeywordGraphInferenceClient(behavior: .reply(reply)))

        let result = await builder.buildGraph(query: "what is Swift", items: makeItems(1), modelName: "qwen3:8b", language: .english)

        #expect(result?.graph.nodes.count == 2)
        #expect(result?.graph.edges.count == 1)
        #expect(result?.resultScores[0]?.keywordIDs == ["n1"])
        #expect(result?.resultScores[0]?.relevance == 0.8)
    }

    @Test func outOfRangeScoresAreClamped() async {
        let reply = #"""
        {"nodes": [{"id": "n1", "label": "A", "relevance": 5.0}, {"id": "n2", "label": "B", "relevance": -3.0}],
        "edges": [{"source": "n1", "target": "n2", "prevalence": 12.0}], "result_links": []}
        """#
        let builder = KeywordGraphBuilder(client: FakeKeywordGraphInferenceClient(behavior: .reply(reply)))

        let result = await builder.buildGraph(query: "q", items: makeItems(1), modelName: "m", language: .english)

        #expect(result?.graph.nodes.first { $0.id == "n1" }?.relevance == 1.0)
        #expect(result?.graph.nodes.first { $0.id == "n2" }?.relevance == 0.0)
        #expect(result?.graph.edges.first?.prevalence == 1.0)
    }

    @Test func duplicateLabelsAreDedupedCaseInsensitively() async {
        let reply = #"""
        {"nodes": [{"id": "n1", "label": "Swift", "relevance": 0.5}, {"id": "n2", "label": "swift", "relevance": 0.9}],
        "edges": [], "result_links": [{"result_index": 1, "keyword_ids": ["n2"], "relevance": 0.4}]}
        """#
        let builder = KeywordGraphBuilder(client: FakeKeywordGraphInferenceClient(behavior: .reply(reply)))

        let result = await builder.buildGraph(query: "q", items: makeItems(1), modelName: "m", language: .english)

        #expect(result?.graph.nodes.count == 1)
        // The duplicate's id ("n2") remaps to the first-kept node ("n1").
        #expect(result?.resultScores[0]?.keywordIDs == ["n1"])
    }

    @Test func nodeCountIsCappedAtMaxNodes() async {
        let nodeList = (1...20).map { #"{"id": "n\#($0)", "label": "Keyword \#($0)", "relevance": 0.5}"# }.joined(separator: ",")
        let reply = #"{"nodes": [\#(nodeList)], "edges": [], "result_links": []}"#
        let builder = KeywordGraphBuilder(client: FakeKeywordGraphInferenceClient(behavior: .reply(reply)), maxNodes: 14)

        let result = await builder.buildGraph(query: "q", items: makeItems(1), modelName: "m", language: .english)

        #expect(result?.graph.nodes.count == 14)
    }

    @Test func danglingAndSelfEdgesAreDropped() async {
        let reply = #"""
        {"nodes": [{"id": "n1", "label": "A", "relevance": 0.5}],
        "edges": [{"source": "n1", "target": "n1", "prevalence": 0.5}, {"source": "n1", "target": "missing", "prevalence": 0.5}],
        "result_links": []}
        """#
        let builder = KeywordGraphBuilder(client: FakeKeywordGraphInferenceClient(behavior: .reply(reply)))

        let result = await builder.buildGraph(query: "q", items: makeItems(1), modelName: "m", language: .english)

        #expect(result?.graph.edges.isEmpty == true)
    }

    @Test func malformedReplyReturnsNil() async {
        let builder = KeywordGraphBuilder(client: FakeKeywordGraphInferenceClient(behavior: .reply("not json")))
        let result = await builder.buildGraph(query: "q", items: makeItems(1), modelName: "m", language: .english)
        #expect(result == nil)
    }

    @Test func failedCallReturnsNil() async {
        let builder = KeywordGraphBuilder(client: FakeKeywordGraphInferenceClient(behavior: .fail))
        let result = await builder.buildGraph(query: "q", items: makeItems(1), modelName: "m", language: .english)
        #expect(result == nil)
    }

    @Test func emptyItemsReturnsNilWithoutCallingTheClient() async {
        let builder = KeywordGraphBuilder(client: FakeKeywordGraphInferenceClient(behavior: .fail))
        let result = await builder.buildGraph(query: "q", items: [], modelName: "m", language: .english)
        #expect(result == nil)
    }

    private let singleNodeReply = #"{"nodes": [{"id": "n1", "label": "Swift", "relevance": 0.9}], "edges": [], "result_links": []}"#

    @Test func previousKeywordsAreListedAndTheContinuityRuleIsAddedToThePrompt() async {
        let client = RecordingKeywordGraphInferenceClient(replyJSON: singleNodeReply)
        let builder = KeywordGraphBuilder(client: client)

        _ = await builder.buildGraph(query: "q", items: makeItems(1), previousKeywords: ["Sakura", "Hanami"], modelName: "m", language: .english)

        #expect(client.userPrompts.first?.contains("Sakura, Hanami") == true)
        #expect(client.systemPrompts.first?.contains("ignore the previous keywords completely") == true)
    }

    @Test func japanesePromptAlsoGetsTheContinuityRule() async {
        let client = RecordingKeywordGraphInferenceClient(replyJSON: singleNodeReply)
        let builder = KeywordGraphBuilder(client: client)

        _ = await builder.buildGraph(query: "q", items: makeItems(1), previousKeywords: ["桜"], modelName: "m", language: .japanese)

        #expect(client.systemPrompts.first?.contains("前のキーワードは完全に無視") == true)
    }

    @Test func firstQuestionPromptMentionsNoPreviousKeywords() async {
        let client = RecordingKeywordGraphInferenceClient(replyJSON: singleNodeReply)
        let builder = KeywordGraphBuilder(client: client)

        _ = await builder.buildGraph(query: "q", items: makeItems(1), modelName: "m", language: .english)

        #expect(client.userPrompts.first?.contains("previous question") == false)
        #expect(client.systemPrompts.first?.contains("previous keywords") == false)
    }
}
