import Testing
@testable import SakuraAgent

struct BilingualTitleFadeViewModelTests {
    @Test @MainActor func undeterminedWithoutReduceMotionStartsCycling() {
        let viewModel = BilingualTitleFadeViewModel()
        viewModel.apply(resolvedLanguage: nil, reduceMotion: false)
        #expect(viewModel.isCycling)
    }

    @Test @MainActor func undeterminedWithReduceMotionDoesNotCycle() {
        let viewModel = BilingualTitleFadeViewModel()
        viewModel.apply(resolvedLanguage: nil, reduceMotion: true)
        #expect(!viewModel.isCycling)
    }

    @Test @MainActor func advanceCycleAlternatesBetweenForms() {
        let viewModel = BilingualTitleFadeViewModel()
        viewModel.apply(resolvedLanguage: nil, reduceMotion: false)
        let first = viewModel.visibleTitle
        viewModel.advanceCycle()
        let second = viewModel.visibleTitle
        viewModel.advanceCycle()
        let third = viewModel.visibleTitle

        #expect(first != second)
        #expect(first == third)
    }

    @Test @MainActor func advanceCycleIsANoOpWhenNotCycling() {
        let viewModel = BilingualTitleFadeViewModel()
        viewModel.apply(resolvedLanguage: .english, reduceMotion: false)
        let before = viewModel.visibleTitle
        viewModel.advanceCycle()
        #expect(viewModel.visibleTitle == before)
    }

    @Test @MainActor func resolvedLanguageStopsCyclingAndShowsThatLanguage() {
        let viewModel = BilingualTitleFadeViewModel()
        viewModel.apply(resolvedLanguage: nil, reduceMotion: false)
        viewModel.apply(resolvedLanguage: .japanese, reduceMotion: false)

        #expect(!viewModel.isCycling)
        #expect(viewModel.visibleTitle == viewModel.titles[.japanese])
    }

    @Test @MainActor func englishResolvedLanguageShowsEnglishTitle() {
        let viewModel = BilingualTitleFadeViewModel()
        viewModel.apply(resolvedLanguage: .english, reduceMotion: false)
        #expect(viewModel.visibleTitle == viewModel.titles[.english])
    }

    // MARK: - Generic (not-hardcoded-to-two) behavior

    @Test @MainActor func orderedLanguagesFollowsSupportedLanguageCaseOrderNotDictionaryOrder() {
        let viewModel = BilingualTitleFadeViewModel(titles: [.english: "SakuraAgent", .japanese: "さくらエージェント"])
        #expect(viewModel.orderedLanguages == SupportedLanguage.allCases.filter { viewModel.titles[$0] != nil })
    }

    @Test @MainActor func singleLanguageNeverCyclesEvenWhileCyclingIsTrue() {
        let viewModel = BilingualTitleFadeViewModel(titles: [.english: "SakuraAgent"])
        viewModel.apply(resolvedLanguage: nil, reduceMotion: false)
        #expect(viewModel.isCycling)
        let before = viewModel.visibleTitle
        viewModel.advanceCycle()
        #expect(viewModel.visibleTitle == before)
        #expect(viewModel.orderedLanguages == [.english])
    }

    @Test @MainActor func resolvingToALanguageWithNoTitleFallsBackToFirstOrderedLanguage() {
        let viewModel = BilingualTitleFadeViewModel(titles: [.english: "SakuraAgent"])
        viewModel.apply(resolvedLanguage: .japanese, reduceMotion: false)
        #expect(viewModel.visibleTitle == "SakuraAgent")
    }
}
