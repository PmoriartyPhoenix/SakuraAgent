import Testing
@testable import SakuraAgent

struct HomeworkHelperSessionTests {
    @Test func promptNeverStatesTheFinalAnswer() {
        let prompt = HomeworkHelperSession.systemPrompt(language: .english)
        #expect(prompt.contains("never"))
        #expect(prompt.contains("final answer"))
    }

    @Test func promptResistsBeingAskedDirectly() {
        let prompt = HomeworkHelperSession.systemPrompt(language: .english)
        #expect(prompt.contains("just tell her"))
    }

    @Test func promptResistsBeingAskedToPretendToBeSomeoneElse() {
        let prompt = HomeworkHelperSession.systemPrompt(language: .english)
        #expect(prompt.contains("pretend to be her teacher"))
    }

    @Test func promptAsksWhatSheHasAlreadyTried() {
        let prompt = HomeworkHelperSession.systemPrompt(language: .english)
        #expect(prompt.contains("already tried"))
    }

    @Test func hintLevelsEscalateToDifferentText() {
        let level0 = HomeworkHelperSession.systemPrompt(language: .english, hintLevel: 0)
        let level1 = HomeworkHelperSession.systemPrompt(language: .english, hintLevel: 1)
        let level2 = HomeworkHelperSession.systemPrompt(language: .english, hintLevel: 2)

        #expect(level0 != level1)
        #expect(level1 != level2)
        #expect(level0 != level2)
    }

    @Test func hintLevelAboveTwoClampsToTheHighestLevel() {
        let level2 = HomeworkHelperSession.systemPrompt(language: .english, hintLevel: 2)
        let level99 = HomeworkHelperSession.systemPrompt(language: .english, hintLevel: 99)
        #expect(level2 == level99)
    }

    @Test func webSearchGuidanceIsOmittedByDefault() {
        let prompt = HomeworkHelperSession.systemPrompt(language: .english)
        #expect(!prompt.contains("untrusted"))
    }

    @Test func webSearchGuidanceWhenIncludedRestrictsToMethodLookups() {
        let prompt = HomeworkHelperSession.systemPrompt(language: .english, includeWebSearchGuidance: true)
        #expect(prompt.contains("never for the literal problem"))
        #expect(prompt.contains(SearchResultSanitizer.systemPromptInstruction(language: .english)))
    }

    @Test func japanesePromptIsNotTheEnglishOne() {
        let english = HomeworkHelperSession.systemPrompt(language: .english)
        let japanese = HomeworkHelperSession.systemPrompt(language: .japanese)
        #expect(english != japanese)
        #expect(!japanese.isEmpty)
    }

    @Test func kanjiRestrictionIsIncludedWhenAGradeLevelIsSet() {
        let prompt = HomeworkHelperSession.systemPrompt(language: .japanese, kanjiGradeLevel: .grade6)
        #expect(prompt.contains(KanjiGradeLevel.grade6.systemPromptInstruction()!))
    }
}
