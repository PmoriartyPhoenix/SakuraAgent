import Testing
@testable import SakuraAgent

struct EnsembleReplyReviewerTests {
    @Test func parsesAnAgreeingReview() async {
        let reply = #"{"agrees": true, "note": ""}"#
        let reviewer = EnsembleReplyReviewer(client: FakeEnsembleReviewInferenceClient(behavior: .reply(reply)))

        let result = await reviewer.review(question: "What's the capital of France?", reply: "Paris", evidence: nil, language: .english)

        #expect(result?.agrees == true)
    }

    @Test func parsesADisagreeingReviewWithANote() async {
        let reply = #"{"agrees": false, "note": "Actually it's Paris, not Lyon."}"#
        let reviewer = EnsembleReplyReviewer(client: FakeEnsembleReviewInferenceClient(behavior: .reply(reply)))

        let result = await reviewer.review(question: "What's the capital of France?", reply: "Lyon", evidence: "capital: Paris", language: .english)

        #expect(result?.agrees == false)
        #expect(result?.note == "Actually it's Paris, not Lyon.")
    }

    @Test func stripsReasoningBeforeParsing() async {
        let reply = #"<think>hmm</think>{"agrees": true, "note": ""}"#
        let reviewer = EnsembleReplyReviewer(client: FakeEnsembleReviewInferenceClient(behavior: .reply(reply)))

        let result = await reviewer.review(question: "q", reply: "r", evidence: nil, language: .english)

        #expect(result?.agrees == true)
    }

    @Test func returnsNilWhenTheClientFails() async {
        let reviewer = EnsembleReplyReviewer(client: FakeEnsembleReviewInferenceClient(behavior: .fail))

        let result = await reviewer.review(question: "q", reply: "r", evidence: nil, language: .english)

        #expect(result == nil)
    }

    @Test func userPromptIncludesEvidenceWhenGiven() {
        let prompt = EnsembleReplyReviewer.buildUserPrompt(question: "q", reply: "r", evidence: "e", language: .english)
        #expect(prompt.contains("e"))
    }

    @Test func userPromptOmitsEvidenceWhenNil() {
        let prompt = EnsembleReplyReviewer.buildUserPrompt(question: "q", reply: "r", evidence: nil, language: .english)
        #expect(!prompt.contains("evidence"))
    }
}
