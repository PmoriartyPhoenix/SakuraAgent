import Testing
import Foundation
@testable import SakuraAgent

struct EnsembleSettingsStoreTests {
    private func makeStore() -> EnsembleSettingsStore {
        let suiteName = "EnsembleSettingsStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        return EnsembleSettingsStore(defaults: defaults)
    }

    @Test func defaultsToEnabledAndThinkingVisible() {
        let store = makeStore()
        #expect(store.isEnabled)
        #expect(store.isThinkingVisible)
    }

    @Test func settingIsEnabledPersistsAndIsReadBack() {
        let store = makeStore()

        store.setIsEnabled(false)

        #expect(!store.isEnabled)
    }

    @Test func settingIsThinkingVisiblePersistsAndIsReadBack() {
        let store = makeStore()

        store.setIsThinkingVisible(false)

        #expect(!store.isThinkingVisible)
    }
}
