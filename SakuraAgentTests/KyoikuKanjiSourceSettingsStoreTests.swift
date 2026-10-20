import Testing
import Foundation
@testable import SakuraAgent

struct KyoikuKanjiSourceSettingsStoreTests {
    private func makeStore() -> KyoikuKanjiSourceSettingsStore {
        let suiteName = "KyoikuKanjiSourceSettingsStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        return KyoikuKanjiSourceSettingsStore(defaults: defaults)
    }

    @Test func defaultsToMEXT() {
        let store = makeStore()
        #expect(store.primaryURL == KyoikuKanjiSourceSettingsStore.defaultPrimaryURL)
    }

    @Test func settingAURLPersistsAndIsReadBack() {
        let store = makeStore()
        let url = URL(string: "https://example.com/kanji")!

        store.setPrimaryURL(url)

        #expect(store.primaryURL == url)
    }
}
