import Testing
import Foundation
@testable import SakuraAgent

struct OllamaServerSettingsStoreTests {
    private let builtInURL = URL(string: "http://127.0.0.1:40501")!

    private func makeStore() -> OllamaServerSettingsStore {
        let suiteName = "OllamaServerSettingsStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        return OllamaServerSettingsStore(defaults: defaults, builtInServerURL: builtInURL)
    }

    @Test func newInstallsUseTheBuiltInServer() {
        let store = makeStore()
        #expect(store.mode == .builtIn)
        #expect(store.baseURL == builtInURL)
    }

    @Test func externalAddressDefaultsToLocalhost() {
        #expect(makeStore().externalBaseURL == URL(string: "http://localhost:11434")!)
    }

    @Test func aPreviouslySavedAddressKeepsUsingThatServer() {
        let store = makeStore()
        let savedURL = URL(string: "http://192.168.1.50:11434")!

        store.setBaseURL(savedURL)

        #expect(store.mode == .external)
        #expect(store.baseURL == savedURL)
    }

    @Test func choosingBuiltInOverridesASavedAddress() {
        let store = makeStore()
        store.setBaseURL(URL(string: "http://192.168.1.50:11434")!)

        store.setMode(.builtIn)

        #expect(store.baseURL == builtInURL)
        #expect(store.externalBaseURL == URL(string: "http://192.168.1.50:11434")!)
    }

    @Test func modeChoicePersists() {
        let store = makeStore()
        store.setMode(.external)
        #expect(store.mode == .external)
        #expect(store.baseURL == store.externalBaseURL)
    }
}
