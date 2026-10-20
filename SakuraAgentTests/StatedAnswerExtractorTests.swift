import Testing
@testable import SakuraAgent

struct StatedAnswerExtractorTests {
    @Test func parsesAFinalAnswer() async {
        let reply = #"{"has_final_answer": true, "stated_answer": "4"}"#
        let extractor = StatedAnswerExtractor(client: FakeStatedAnswerExtractionInferenceClient(behavior: .reply(reply)))

        let result = await extractor.extract(assistantReply: "So x = 4.", language: .english)

        #expect(result?.hasFinalAnswer == true)
        #expect(result?.statedAnswer == "4")
    }

    @Test func parsesNoFinalAnswerYet() async {
        let reply = #"{"has_final_answer": false, "stated_answer": ""}"#
        let extractor = StatedAnswerExtractor(client: FakeStatedAnswerExtractionInferenceClient(behavior: .reply(reply)))

        let result = await extractor.extract(assistantReply: "What have you tried so far?", language: .english)

        #expect(result?.hasFinalAnswer == false)
    }

    @Test func stripsReasoningBeforeParsing() async {
        let reply = #"<think>let me check</think>{"has_final_answer": true, "stated_answer": "12"}"#
        let extractor = StatedAnswerExtractor(client: FakeStatedAnswerExtractionInferenceClient(behavior: .reply(reply)))

        let result = await extractor.extract(assistantReply: "The answer is 12.", language: .english)

        #expect(result?.statedAnswer == "12")
    }

    @Test func returnsNilWhenTheClientFails() async {
        let extractor = StatedAnswerExtractor(client: FakeStatedAnswerExtractionInferenceClient(behavior: .fail))

        let result = await extractor.extract(assistantReply: "anything", language: .english)

        #expect(result == nil)
    }
}
