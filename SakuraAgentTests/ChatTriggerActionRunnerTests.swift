import Testing
@testable import SakuraAgent

@MainActor
struct ChatTriggerActionRunnerTests {
    private func makeEntry(kanji: String, reading: String, glosses: [String]) -> DictionaryEntry {
        DictionaryEntry(kanji: kanji, reading: reading, glosses: glosses, source: .jmdict, grade: nil)
    }

    @Test func kanjiLookupAnswersInstantlyFromTheDictionaryWithNoLLMCall() async {
        let index = DictionaryIndex()
        index.replaceEntries([makeEntry(kanji: "自由", reading: "じゆう", glosses: ["freedom", "liberty"])], for: .jmdict)
        // A client that always fails proves the dictionary path is what answered.
        let runner = ChatTriggerActionRunner(client: FakeTextTransformInferenceClient(behavior: .fail), dictionary: DictionaryLookupStore(index: index))

        let result = await runner.run(action: ChatTrigger.kanjiLookup.action, kind: .kanjiLookup, on: "自由")

        #expect(result?.contains("自由") == true)
        #expect(result?.contains("じゆう") == true)
    }

    @Test func kanjiLookupResolvesEnglishToKanjiFromTheDictionary() async {
        let index = DictionaryIndex()
        index.replaceEntries([makeEntry(kanji: "自由", reading: "じゆう", glosses: ["freedom"])], for: .jmdict)
        let runner = ChatTriggerActionRunner(client: FakeTextTransformInferenceClient(behavior: .fail), dictionary: DictionaryLookupStore(index: index))

        let result = await runner.run(action: ChatTrigger.kanjiLookup.action, kind: .kanjiLookup, on: "freedom")

        #expect(result?.contains("自由") == true)
    }

    @Test func translateFallsBackToTheLLMWhenNothingIsInTheDictionary() async {
        let runner = ChatTriggerActionRunner(
            client: FakeTextTransformInferenceClient(behavior: .reply(#"{"result": "おはようございます"}"#)),
            dictionary: DictionaryLookupStore(index: DictionaryIndex())
        )

        let result = await runner.run(action: ChatTrigger.translateToJapanese.action, kind: .translate, on: "good morning")

        #expect(result == "おはようございます")
    }

    @Test func returnsNilWhenBothTheDictionaryAndTheLLMFail() async {
        let runner = ChatTriggerActionRunner(client: FakeTextTransformInferenceClient(behavior: .fail), dictionary: DictionaryLookupStore(index: DictionaryIndex()))

        let result = await runner.run(action: ChatTrigger.translateToJapanese.action, kind: .translate, on: "a whole sentence the dictionary won't have verbatim")

        #expect(result == nil)
    }

    @Test func returnsNilWhenTheLLMRepliesWithUnparseableJSON() async {
        let runner = ChatTriggerActionRunner(client: FakeTextTransformInferenceClient(behavior: .reply("not json")), dictionary: DictionaryLookupStore(index: DictionaryIndex()))

        let result = await runner.run(action: ChatTrigger.translateToJapanese.action, kind: .translate, on: "good morning")

        #expect(result == nil)
    }
}
