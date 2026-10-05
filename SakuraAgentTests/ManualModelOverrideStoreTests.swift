import Testing
import Foundation
@testable import SakuraAgent

struct ManualModelOverrideStoreTests {
    private func makeStore() -> ManualModelOverrideStore {
        let suiteName = "SakuraAgentTests.ManualModelOverrideStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        return ManualModelOverrideStore(defaults: defaults)
    }

    @Test func defaultsToAutoWhenNothingIsPinned() {
        let store = makeStore()
        #expect(store.pinnedModelName == nil)
    }

    @Test func settingAModelPersistsIt() {
        let store = makeStore()
        store.setPinnedModel("qwen3:4b")
        #expect(store.pinnedModelName == "qwen3:4b")
    }

    @Test func clearingReturnsToAuto() {
        let store = makeStore()
        store.setPinnedModel("qwen3:4b")
        store.setPinnedModel(nil)
        #expect(store.pinnedModelName == nil)
    }
}
