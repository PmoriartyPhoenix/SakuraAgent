import Testing
import Foundation
@testable import SakuraAgent

struct LanguagePreferenceControllerTests {
    private let japaneseSentence = "これは言語検出のテストのための日本語の文章です。"
    private let englishSentence = "This is a simple English sentence for testing language detection."

    /// A controller with its own store and its own `AppLanguage`, so tests never share state.
    @MainActor
    private func makeController(appLanguage: AppLanguage = AppLanguage()) -> LanguagePreferenceController {
        let suiteName = "SakuraAgentTests.LanguagePreferenceControllerTests.\(UUID().uuidString)"
        let store = LanguagePreferenceStore(defaults: UserDefaults(suiteName: suiteName)!)
        return LanguagePreferenceController(detector: InputLanguageDetector(), store: store, appLanguage: appLanguage)
    }

    @Test @MainActor func startsFromTheStoresCurrentPreference() {
        let controller = makeController()
        #expect(controller.preference == .undetermined)
    }

    @Test @MainActor func userInputUpdatesToAutomaticWhenNotPinned() {
        let controller = makeController()
        controller.handleUserInput(japaneseSentence)
        #expect(controller.preference == .automatic(.japanese))
    }

    @Test @MainActor func ambiguousInputLeavesPreferenceUnchanged() {
        let controller = makeController()
        controller.handleUserInput("ok")
        #expect(controller.preference == .undetermined)
    }

    @Test @MainActor func aPinnedLanguageHoldsWhileTheUserKeepsWritingInThatLanguage() {
        let controller = makeController()
        controller.selectManualLanguage(.english)
        controller.handleUserInput(englishSentence)
        #expect(controller.preference == .manual(.english))
    }

    @Test @MainActor func writingInAnotherLanguageReleasesThePinAndTheAppFollows() {
        let controller = makeController()
        controller.selectManualLanguage(.english)
        controller.handleUserInput(japaneseSentence)
        #expect(controller.preference == .automatic(.japanese))
    }

    @Test @MainActor func anExplicitRequestSurvivesTheUserKeepingOnWritingInTheirOwnLanguage() {
        let controller = makeController()
        controller.handleUserInput(japaneseSentence)
        // The assistant is asked "answer in English" (in Japanese) and pins English.
        controller.selectManualLanguage(.english)
        controller.handleUserInput(japaneseSentence)
        #expect(controller.preference == .manual(.english))
    }

    @Test @MainActor func switchingLanguageInWritingAfterAPinStillFollows() {
        let controller = makeController()
        controller.handleUserInput(japaneseSentence)
        controller.selectManualLanguage(.japanese)
        controller.handleUserInput(englishSentence)
        #expect(controller.preference == .automatic(.english))
    }

    @Test @MainActor func selectingAutoReturnsToDetection() {
        let controller = makeController()
        controller.handleUserInput(englishSentence)
        controller.selectManualLanguage(.japanese)
        controller.selectManualLanguage(nil)
        #expect(controller.preference == .automatic(.english))
    }

    @Test @MainActor func languageForModelPromptFallsBackToEnglishWhileUndetermined() {
        let controller = makeController()
        #expect(controller.languageForModelPrompt == .english)
    }

    @Test @MainActor func languageForModelPromptReflectsResolvedLanguage() {
        let controller = makeController()
        controller.selectManualLanguage(.japanese)
        #expect(controller.languageForModelPrompt == .japanese)
    }

    @Test @MainActor func theAppsVisibleLanguageFollowsEveryPreferenceChange() {
        let appLanguage = AppLanguage()
        let controller = makeController(appLanguage: appLanguage)
        #expect(appLanguage.language == nil)

        controller.selectManualLanguage(.japanese)
        #expect(appLanguage.language == .japanese)

        controller.handleUserInput(englishSentence)
        #expect(appLanguage.language == .english)

        controller.selectManualLanguage(.japanese)
        controller.selectManualLanguage(nil)
        #expect(appLanguage.language == .english)
    }

    @Test @MainActor func theVisibleLanguageIsSetAtStartupFromTheStoredPreference() {
        let suiteName = "SakuraAgentTests.LanguagePreferenceControllerTests.\(UUID().uuidString)"
        let store = LanguagePreferenceStore(defaults: UserDefaults(suiteName: suiteName)!)
        store.setManualLanguage(.japanese)
        let appLanguage = AppLanguage()

        _ = LanguagePreferenceController(detector: InputLanguageDetector(), store: store, appLanguage: appLanguage)

        #expect(appLanguage.language == .japanese)
    }
}
