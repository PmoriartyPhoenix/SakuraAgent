import Testing
import Foundation
@testable import SakuraAgent

struct WebSearchSettingsStoreTests {
    private func makeStore() -> WebSearchSettingsStore {
        let suiteName = "SakuraAgentTests.WebSearchSettingsStoreTests.\(UUID().uuidString)"
        return WebSearchSettingsStore(defaults: UserDefaults(suiteName: suiteName)!)
    }

    @Test func defaultsToEachModesOwnWebSearchDefault() {
        let store = makeStore()
        #expect(store.isEnabled(for: .generalHelper) == AssistantMode.generalHelper.isWebSearchEnabledByDefault)
        #expect(store.isEnabled(for: .websiteHelper) == AssistantMode.websiteHelper.isWebSearchEnabledByDefault)
        #expect(store.isEnabled(for: .homeworkHelper) == AssistantMode.homeworkHelper.isWebSearchEnabledByDefault)
    }

    @Test func settingEnabledPersistsItPerMode() {
        let store = makeStore()
        store.setEnabled(true, for: .websiteHelper)
        #expect(store.isEnabled(for: .websiteHelper))
        // Other modes are untouched.
        #expect(store.isEnabled(for: .homeworkHelper) == AssistantMode.homeworkHelper.isWebSearchEnabledByDefault)
    }

    @Test func settingDisabledOverridesAModeThatDefaultsOn() {
        let store = makeStore()
        store.setEnabled(false, for: .generalHelper)
        #expect(!store.isEnabled(for: .generalHelper))
    }

    @Test func defaultsToLocalhost8080WhenNothingIsStored() {
        let store = makeStore()
        #expect(store.searxngBaseURL == URL(string: "http://localhost:8080")!)
    }

    @Test func settingTheBaseURLPersistsIt() {
        let store = makeStore()
        store.setSearxngBaseURL(URL(string: "http://192.168.1.50:8080")!)
        #expect(store.searxngBaseURL == URL(string: "http://192.168.1.50:8080")!)
    }
}
