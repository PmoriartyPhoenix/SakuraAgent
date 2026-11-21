import Testing
import Foundation
@testable import SakuraAgent

struct EnsembleSettingsStoreTests {
    private func makeStore() -> EnsembleSettingsStore {
        EnsembleSettingsStore(defaults: UserDefaults(suiteName: "EnsembleSettingsStoreTests.\(UUID().uuidString)")!)
    }

    @Test func panelModelCountDefaultsToThree() {
        #expect(makeStore().panelModelCount == 3)
    }

    @Test func panelModelCountPersists() {
        let store = makeStore()
        store.setPanelModelCount(5)
        #expect(store.panelModelCount == 5)
    }

    @Test func panelModelCountIsClamped() {
        let store = makeStore()
        store.setPanelModelCount(9)
        #expect(store.panelModelCount == 9)
        store.setPanelModelCount(0)
        #expect(store.panelModelCount == 3)
    }
}
