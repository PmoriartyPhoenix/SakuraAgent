import Testing
import Foundation
@testable import SakuraAgent

struct LanguagePreferenceStoreTests {
    private func makeStore() -> LanguagePreferenceStore {
        let suiteName = "SakuraAgentTests.LanguagePreferenceStoreTests.\(UUID().uuidString)"
        return LanguagePreferenceStore(defaults: UserDefaults(suiteName: suiteName)!)
    }

    @Test func startsUndeterminedWhenNothingIsStored() {
        let store = makeStore()
        #expect(store.currentPreference() == .undetermined)
    }

    @Test func lastDetectedLanguageBecomesAutomaticPreference() {
        let store = makeStore()
        store.setLastDetectedLanguage(.japanese)
        #expect(store.currentPreference() == .automatic(.japanese))
    }

    @Test func manualLanguageWinsOverLastDetected() {
        let store = makeStore()
        store.setLastDetectedLanguage(.japanese)
        store.setManualLanguage(.english)
        #expect(store.currentPreference() == .manual(.english))
    }

    @Test func clearingManualLanguageFallsBackToLastDetected() {
        let store = makeStore()
        store.setLastDetectedLanguage(.japanese)
        store.setManualLanguage(.english)
        store.setManualLanguage(nil)
        #expect(store.currentPreference() == .automatic(.japanese))
    }

    @Test func clearingManualLanguageWithNoDetectionFallsBackToUndetermined() {
        let store = makeStore()
        store.setManualLanguage(.english)
        store.setManualLanguage(nil)
        #expect(store.currentPreference() == .undetermined)
    }

    @Test func resolvedLanguageReflectsEachPreferenceCase() {
        #expect(LanguagePreference.undetermined.resolvedLanguage == nil)
        #expect(LanguagePreference.automatic(.japanese).resolvedLanguage == .japanese)
        #expect(LanguagePreference.manual(.english).resolvedLanguage == .english)
    }
}
