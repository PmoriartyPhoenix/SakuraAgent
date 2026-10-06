import Testing
import Foundation
@testable import SakuraAgent

struct WebsitePlanProgressStoreTests {
    private func makeStore() -> WebsitePlanProgressStore {
        let suiteName = "SakuraAgentTests.WebsitePlanProgressStoreTests.\(UUID().uuidString)"
        return WebsitePlanProgressStore(defaults: UserDefaults(suiteName: suiteName)!)
    }

    private func makePlan(id: String, fileName: String, importDate: Date) -> WebsitePlan {
        WebsitePlan(
            id: id,
            fileName: fileName,
            importDate: importDate,
            sections: [
                WebsitePlanSection(id: "section-0", title: "Section", steps: [
                    WebsitePlanStep(id: "step-0", title: "First"),
                    WebsitePlanStep(id: "step-1", title: "Second"),
                ]),
            ],
            currentStepID: "step-0"
        )
    }

    @Test func startsWithNoPlans() {
        #expect(makeStore().allPlans().isEmpty)
    }

    @Test func savedPlanCanBeReadBack() {
        let store = makeStore()
        let plan = makePlan(id: "plan-1", fileName: "a.md", importDate: Date())
        store.savePlan(plan)

        #expect(store.plan(id: "plan-1") == plan)
    }

    @Test func multiplePlansAreAllRetained() {
        let store = makeStore()
        store.savePlan(makePlan(id: "plan-1", fileName: "a.md", importDate: Date(timeIntervalSinceReferenceDate: 100)))
        store.savePlan(makePlan(id: "plan-2", fileName: "b.md", importDate: Date(timeIntervalSinceReferenceDate: 200)))

        #expect(Set(store.allPlans().map(\.id)) == ["plan-1", "plan-2"])
    }

    @Test func mostRecentlyImportedPlanComesFirst() {
        let store = makeStore()
        store.savePlan(makePlan(id: "older", fileName: "a.md", importDate: Date(timeIntervalSinceReferenceDate: 100)))
        store.savePlan(makePlan(id: "newer", fileName: "b.md", importDate: Date(timeIntervalSinceReferenceDate: 200)))

        #expect(store.allPlans().first?.id == "newer")
    }

    @Test func settingAStepCompleteUpdatesOnlyThatStep() {
        let store = makeStore()
        store.savePlan(makePlan(id: "plan-1", fileName: "a.md", importDate: Date()))

        store.setStepComplete(true, stepID: "step-0", planID: "plan-1")

        let plan = store.plan(id: "plan-1")
        #expect(plan?.sections[0].steps[0].isComplete == true)
        #expect(plan?.sections[0].steps[1].isComplete == false)
    }

    @Test func settingCurrentStepUpdatesThePlan() {
        let store = makeStore()
        store.savePlan(makePlan(id: "plan-1", fileName: "a.md", importDate: Date()))

        store.setCurrentStep("step-1", planID: "plan-1")

        #expect(store.plan(id: "plan-1")?.currentStepID == "step-1")
    }

    @Test func deletingAPlanRemovesOnlyThatPlan() {
        let store = makeStore()
        store.savePlan(makePlan(id: "plan-1", fileName: "a.md", importDate: Date()))
        store.savePlan(makePlan(id: "plan-2", fileName: "b.md", importDate: Date()))

        store.deletePlan(id: "plan-1")

        #expect(store.plan(id: "plan-1") == nil)
        #expect(store.plan(id: "plan-2") != nil)
    }

    @Test func savingAPlanWithAnExistingIDReplacesIt() {
        let store = makeStore()
        let date = Date()
        store.savePlan(makePlan(id: "plan-1", fileName: "a.md", importDate: date))
        var updated = makePlan(id: "plan-1", fileName: "a.md", importDate: date)
        updated.sections[0].steps[0].isComplete = true
        store.savePlan(updated)

        #expect(store.allPlans().count == 1)
        #expect(store.plan(id: "plan-1")?.sections[0].steps[0].isComplete == true)
    }

    @Test func percentCompleteReflectsCompletedSteps() {
        var plan = makePlan(id: "plan-1", fileName: "a.md", importDate: Date())
        plan.sections[0].steps[0].isComplete = true
        #expect(plan.percentComplete == 0.5)
    }

    @Test func percentCompleteIsZeroForAPlanWithNoSteps() {
        let plan = WebsitePlan(id: "empty", fileName: "empty.md", importDate: Date(), sections: [], currentStepID: nil)
        #expect(plan.percentComplete == 0)
    }
}
