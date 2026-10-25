import Testing
import Foundation
@testable import SakuraAgent

struct ChatTriggerSettingsStoreTests {
    private func makeStore() -> ChatTriggerSettingsStore {
        let suiteName = "ChatTriggerSettingsStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        return ChatTriggerSettingsStore(defaults: defaults)
    }

    private func makeCustomTrigger(phrase: String = "make it formal") -> ChatTrigger {
        ChatTrigger(
            id: UUID(),
            phrases: [phrase],
            action: ChatTriggerAction(summary: "Formalize", instruction: "Make the text more formal."),
            isBuiltIn: false,
            kind: .custom
        )
    }

    @Test func startsWithNoCustomTriggers() {
        #expect(makeStore().customTriggers.isEmpty)
    }

    @Test func addedCustomTriggerPersistsAndIsReadBack() {
        let store = makeStore()
        let trigger = makeCustomTrigger()
        store.addCustomTrigger(trigger)

        #expect(store.customTriggers == [trigger])
    }

    @Test func removingByIDDropsOnlyThatTrigger() {
        let store = makeStore()
        let first = makeCustomTrigger(phrase: "make it formal")
        let second = makeCustomTrigger(phrase: "make it casual")
        store.addCustomTrigger(first)
        store.addCustomTrigger(second)

        store.removeCustomTrigger(id: first.id)

        #expect(store.customTriggers == [second])
    }

    @Test func allTriggersListsBuiltInsBeforeCustomOnes() {
        let store = makeStore()
        let custom = makeCustomTrigger()
        store.addCustomTrigger(custom)

        let all = store.allTriggers
        #expect(Array(all.prefix(ChatTrigger.builtIns.count)) == ChatTrigger.builtIns)
        #expect(all.last == custom)
    }
}
