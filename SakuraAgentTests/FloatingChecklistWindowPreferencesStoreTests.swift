import Testing
import Foundation
@testable import SakuraAgent

struct FloatingChecklistWindowPreferencesStoreTests {
    private func makeStore() -> FloatingChecklistWindowPreferencesStore {
        let suiteName = "SakuraAgentTests.FloatingChecklistWindowPreferencesStoreTests.\(UUID().uuidString)"
        return FloatingChecklistWindowPreferencesStore(defaults: UserDefaults(suiteName: suiteName)!)
    }

    @Test func defaultsToFullyOpaqueAndNotCollapsed() {
        let store = makeStore()
        #expect(store.opacity == 1.0)
        #expect(store.isCollapsed == false)
    }

    @Test func settingOpacityPersistsIt() {
        let store = makeStore()
        store.setOpacity(0.6)
        #expect(store.opacity == 0.6)
    }

    @Test func opacityIsClampedToAMinimumOfTwoTenths() {
        let store = makeStore()
        store.setOpacity(-1)
        #expect(store.opacity == 0.2)
    }

    @Test func opacityIsClampedToAMaximumOfOne() {
        let store = makeStore()
        store.setOpacity(5)
        #expect(store.opacity == 1.0)
    }

    @Test func settingIsCollapsedPersistsIt() {
        let store = makeStore()
        store.setIsCollapsed(true)
        #expect(store.isCollapsed)
    }
}
