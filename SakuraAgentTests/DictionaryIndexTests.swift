import Testing
@testable import SakuraAgent

struct DictionaryIndexTests {
    private func makeEntry(kanji: String, reading: String, glosses: [String], source: DictionarySource = .jmdict) -> DictionaryEntry {
        DictionaryEntry(kanji: kanji, reading: reading, glosses: glosses, source: source, grade: nil)
    }

    @Test func forwardLookupFindsByKanjiOrReading() {
        let index = DictionaryIndex()
        let entry = makeEntry(kanji: "日本語", reading: "にほんご", glosses: ["Japanese (language)"])
        index.replaceEntries([entry], for: .jmdict)

        #expect(index.lookup("日本語") == [entry])
        #expect(index.lookup("にほんご") == [entry])
        #expect(index.lookup("  日本語  ") == [entry]) // trimmed
    }

    @Test func lookupIsCaseInsensitiveForRomanizedEntries() {
        let index = DictionaryIndex()
        let entry = makeEntry(kanji: "", reading: "Tokyo", glosses: ["Tokyo"], source: .jmnedict)
        index.replaceEntries([entry], for: .jmnedict)

        #expect(index.lookup("tokyo") == [entry])
        #expect(index.lookup("TOKYO") == [entry])
    }

    @Test func reverseLookupFindsByGlossWord() {
        let index = DictionaryIndex()
        let entry = makeEntry(kanji: "自由", reading: "じゆう", glosses: ["freedom", "liberty"])
        index.replaceEntries([entry], for: .jmdict)

        #expect(index.lookupByGloss("freedom") == [entry])
        #expect(index.lookupByGloss("FREEDOM") == [entry])
    }

    @Test func reverseLookupRequiresEveryWordToMatch() {
        let index = DictionaryIndex()
        let freedom = makeEntry(kanji: "自由", reading: "じゆう", glosses: ["freedom"])
        let freeTime = makeEntry(kanji: "暇", reading: "ひま", glosses: ["free time", "leisure"])
        index.replaceEntries([freedom, freeTime], for: .jmdict)

        // "free" alone matches both entries' gloss words ("freedom" does NOT
        // contain the standalone token "free" though — tokenizing splits on
        // non-alphanumerics, and "freedom" is one token, not "free"+"dom").
        #expect(index.lookupByGloss("free time") == [freeTime])
    }

    @Test func replaceEntriesDropsOnlyThatSourcesPreviousData() {
        let index = DictionaryIndex()
        let jmdictEntry = makeEntry(kanji: "日本語", reading: "にほんご", glosses: ["Japanese"], source: .jmdict)
        let kanjidicEntry = makeEntry(kanji: "日", reading: "ひ", glosses: ["day", "sun"], source: .kanjidic)
        index.replaceEntries([jmdictEntry], for: .jmdict)
        index.replaceEntries([kanjidicEntry], for: .kanjidic)

        index.replaceEntries([], for: .jmdict) // simulate a re-fetch that found nothing

        #expect(index.lookup("日本語").isEmpty)
        #expect(index.lookup("日") == [kanjidicEntry])
    }

    @Test func lookupForUnknownTextReturnsEmpty() {
        let index = DictionaryIndex()
        #expect(index.lookup("nonexistent").isEmpty)
        #expect(index.lookupByGloss("nonexistent").isEmpty)
    }
}
