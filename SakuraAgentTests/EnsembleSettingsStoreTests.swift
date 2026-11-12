import Testing
import Foundation
@testable import SakuraAgent

struct EnsembleSettingsStoreTests {
    private func makeStore() -> EnsembleSettingsStore {
        EnsembleSettingsStore(defaults: UserDefaults(suiteName: "EnsembleSettingsStoreTests.\(UUID().uuidString)")!)
    }

    @Test func panelModelCountDefaultsToTwo() {
        #expect(makeStore().panelModelCount == 2)
    }

    @Test func panelModelCountPersists() {
        let store = makeStore()
        store.setPanelModelCount(3)
        #expect(store.panelModelCount == 3)
    }

    @Test func panelModelCountIsClamped() {
        let store = makeStore()
        store.setPanelModelCount(99)
        #expect(store.panelModelCount == 3)
        store.setPanelModelCount(0)
        #expect(store.panelModelCount == 1)
    }
}
