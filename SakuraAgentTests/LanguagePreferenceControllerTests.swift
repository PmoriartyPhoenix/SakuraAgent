import Testing
import Foundation
@testable import SakuraAgent

struct LanguagePreferenceControllerTests {
    @MainActor
    private func makeController() -> LanguagePreferenceController {
        let suiteName = "SakuraAgentTests.LanguagePreferenceControllerTests.\(UUID().uuidString)"
        let store = LanguagePreferenceStore(defaults: UserDefaults(suiteName: suiteName)!)
        return LanguagePreferenceController(detector: InputLanguageDetector(), store: store)
    }

    @Test @MainActor func startsFromTheStoresCurrentPreference() {
        let controller = makeController()
        #expect(controller.preference == .undetermined)
    }

    @Test @MainActor func userInputUpdatesToAutomaticWhenNotPinned() {
        let controller = makeController()
        controller.handleUserInput("これは言語検出のテストのための日本語の文章です。")
        #expect(controller.preference == .automatic(.japanese))
    }

    @Test @MainActor func ambiguousInputLeavesPreferenceUnchanged() {
        let controller = makeController()
        controller.handleUserInput("ok")
        #expect(controller.preference == .undetermined)
    }

    @Test @MainActor func manualSelectionWinsOverSubsequentInput() {
        let controller = makeController()
        controller.selectManualLanguage(.english)
        controller.handleUserInput("これは言語検出のテストのための日本語の文章です。")
        #expect(controller.preference == .manual(.english))
    }

    @Test @MainActor func selectingAutoReturnsToDetection() {
        let controller = makeController()
        controller.handleUserInput("This is a simple English sentence for testing language detection.")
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
}
