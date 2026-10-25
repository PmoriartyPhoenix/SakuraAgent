import Testing
@testable import SakuraAgent

struct ChatTriggerRuleSuggesterTests {
    @Test func successfulReplyDecodesIntoASuggestion() async {
        let client = FakeChatTriggerRuleSuggestionInferenceClient(behavior: .reply(
            #"{"trigger_phrase": "make it formal", "summary": "Formalize", "instruction": "Rewrite the text in a more formal, professional tone."}"#
        ))
        let suggester = ChatTriggerRuleSuggester(client: client)

        let suggestion = await suggester.suggest(description: "when I say 'formal', make my last message sound more professional")

        #expect(suggestion?.phrase == "make it formal")
        #expect(suggestion?.summary == "Formalize")
        #expect(suggestion?.instruction == "Rewrite the text in a more formal, professional tone.")
    }

    @Test func malformedReplyReturnsNil() async {
        let suggester = ChatTriggerRuleSuggester(client: FakeChatTriggerRuleSuggestionInferenceClient(behavior: .reply("not json")))
        let suggestion = await suggester.suggest(description: "anything")
        #expect(suggestion == nil)
    }

    @Test func failedCallReturnsNil() async {
        let suggester = ChatTriggerRuleSuggester(client: FakeChatTriggerRuleSuggestionInferenceClient(behavior: .fail))
        let suggestion = await suggester.suggest(description: "anything")
        #expect(suggestion == nil)
    }

    @Test func emptyTriggerPhraseIsTreatedAsFailure() async {
        let client = FakeChatTriggerRuleSuggestionInferenceClient(behavior: .reply(
            #"{"trigger_phrase": "", "summary": "Formalize", "instruction": "Rewrite the text formally."}"#
        ))
        let suggestion = await ChatTriggerRuleSuggester(client: client).suggest(description: "anything")
        #expect(suggestion == nil)
    }
}
