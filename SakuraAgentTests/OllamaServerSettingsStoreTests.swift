import Testing
import Foundation
@testable import SakuraAgent

struct OllamaServerSettingsStoreTests {
    private func makeStore() -> OllamaServerSettingsStore {
        let suiteName = "OllamaServerSettingsStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        return OllamaServerSettingsStore(defaults: defaults)
    }

    @Test func defaultsToLocalhost() {
        let store = makeStore()
        #expect(store.baseURL == URL(string: "http://localhost:11434")!)
    }

    @Test func setBaseURLPersistsAndIsReadBack() {
        let store = makeStore()
        let newURL = URL(string: "http://192.168.1.50:11434")!

        store.setBaseURL(newURL)

        #expect(store.baseURL == newURL)
    }
}
