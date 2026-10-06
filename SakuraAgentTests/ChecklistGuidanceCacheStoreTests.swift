import Testing
import Foundation
@testable import SakuraAgent

struct ChecklistGuidanceCacheStoreTests {
    private func makeStore() -> ChecklistGuidanceCacheStore {
        let suiteName = "SakuraAgentTests.ChecklistGuidanceCacheStoreTests.\(UUID().uuidString)"
        return ChecklistGuidanceCacheStore(defaults: UserDefaults(suiteName: suiteName)!)
    }

    @Test func startsWithNoCachedGuidance() {
        let store = makeStore()
        #expect(store.cachedGuidance(planID: "p1", stepID: "s1", language: .english) == nil)
    }

    @Test func savedGuidanceCanBeReadBack() {
        let store = makeStore()
        let guidance = ChecklistItemGuidance(helpText: "Click Add Page", suggestedPrompts: ["Explain this step"])
        store.setGuidance(guidance, planID: "p1", stepID: "s1", language: .english)

        #expect(store.cachedGuidance(planID: "p1", stepID: "s1", language: .english) == guidance)
    }

    @Test func differentLanguagesAreCachedSeparately() {
        let store = makeStore()
        let english = ChecklistItemGuidance(helpText: "Click Add Page", suggestedPrompts: [])
        let japanese = ChecklistItemGuidance(helpText: "ページを追加をクリック", suggestedPrompts: [])
        store.setGuidance(english, planID: "p1", stepID: "s1", language: .english)
        store.setGuidance(japanese, planID: "p1", stepID: "s1", language: .japanese)

        #expect(store.cachedGuidance(planID: "p1", stepID: "s1", language: .english) == english)
        #expect(store.cachedGuidance(planID: "p1", stepID: "s1", language: .japanese) == japanese)
    }

    @Test func differentStepsOnTheSamePlanAreCachedSeparately() {
        let store = makeStore()
        let first = ChecklistItemGuidance(helpText: "First step help", suggestedPrompts: [])
        let second = ChecklistItemGuidance(helpText: "Second step help", suggestedPrompts: [])
        store.setGuidance(first, planID: "p1", stepID: "s1", language: .english)
        store.setGuidance(second, planID: "p1", stepID: "s2", language: .english)

        #expect(store.cachedGuidance(planID: "p1", stepID: "s1", language: .english) == first)
        #expect(store.cachedGuidance(planID: "p1", stepID: "s2", language: .english) == second)
    }
}
