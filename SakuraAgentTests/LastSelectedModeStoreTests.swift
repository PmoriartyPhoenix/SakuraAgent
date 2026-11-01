import Foundation
import Testing
@testable import SakuraAgent

struct LastSelectedModeStoreTests {
    private func makeStore() -> LastSelectedModeStore {
        let suiteName = "LastSelectedModeStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        return LastSelectedModeStore(defaults: defaults)
    }

    @Test func startsWithNoSelectionSaved() {
        let store = makeStore()
        #expect(store.lastSelection == nil)
    }

    @Test func savingAutoCanBeReadBack() {
        let store = makeStore()
        store.setLastSelection(.auto)
        #expect(store.lastSelection == .auto)
    }

    @Test func savingASpecificModeCanBeReadBack() {
        let store = makeStore()
        store.setLastSelection(.specific(.homeworkHelper))
        #expect(store.lastSelection == .specific(.homeworkHelper))
    }

    @Test func savingOverwritesThePreviousSelection() {
        let store = makeStore()
        store.setLastSelection(.specific(.websiteHelper))
        store.setLastSelection(.auto)
        #expect(store.lastSelection == .auto)

        store.setLastSelection(.specific(.generalHelper))
        #expect(store.lastSelection == .specific(.generalHelper))
    }
}
