import Testing
import Foundation
@testable import SakuraAgent

struct WebsitePlanProgressControllerTests {
    private func makePlan(id: String = "plan-1") -> WebsitePlan {
        WebsitePlan(
            id: id,
            fileName: "a.md",
            importDate: Date(),
            sections: [
                WebsitePlanSection(id: "section-0", title: "Section", steps: [
                    WebsitePlanStep(id: "step-0", title: "First"),
                    WebsitePlanStep(id: "step-1", title: "Second"),
                ]),
            ],
            currentStepID: "step-0"
        )
    }

    private func makeStore() -> WebsitePlanProgressStore {
        let suiteName = "SakuraAgentTests.WebsitePlanProgressControllerTests.\(UUID().uuidString)"
        return WebsitePlanProgressStore(defaults: UserDefaults(suiteName: suiteName)!)
    }

    @Test @MainActor func settingAStepCompleteUpdatesActivePlanImmediately() {
        let controller = WebsitePlanProgressController(store: makeStore(), activePlan: makePlan())
        controller.setStepComplete(true, stepID: "step-0")
        #expect(controller.activePlan?.sections[0].steps[0].isComplete == true)
    }

    @Test @MainActor func settingAStepCompletePersiststoTheStore() {
        let store = makeStore()
        let controller = WebsitePlanProgressController(store: store)
        controller.setActivePlan(makePlan())
        controller.setStepComplete(true, stepID: "step-0")
        #expect(store.plan(id: "plan-1")?.sections[0].steps[0].isComplete == true)
    }

    @Test @MainActor func settingAStepCompleteWithNoActivePlanIsANoOp() {
        let controller = WebsitePlanProgressController(store: makeStore(), activePlan: nil)
        controller.setStepComplete(true, stepID: "step-0")
        #expect(controller.activePlan == nil)
    }

    @Test @MainActor func settingCurrentStepUpdatesActivePlanAndStore() {
        let store = makeStore()
        let controller = WebsitePlanProgressController(store: store)
        controller.setActivePlan(makePlan())
        controller.setCurrentStep("step-1")
        #expect(controller.activePlan?.currentStepID == "step-1")
        #expect(store.plan(id: "plan-1")?.currentStepID == "step-1")
    }

    @Test @MainActor func settingActivePlanSavesItToHistory() {
        let store = makeStore()
        let controller = WebsitePlanProgressController(store: store)
        controller.setActivePlan(makePlan())
        #expect(store.plan(id: "plan-1") != nil)
    }

    @Test @MainActor func deletingTheActivePlanClearsIt() {
        let store = makeStore()
        let controller = WebsitePlanProgressController(store: store, activePlan: makePlan())
        controller.deletePlan(id: "plan-1")
        #expect(controller.activePlan == nil)
        #expect(store.plan(id: "plan-1") == nil)
    }

    @Test @MainActor func deletingADifferentPlanLeavesTheActiveOneAlone() {
        let store = makeStore()
        let controller = WebsitePlanProgressController(store: store, activePlan: makePlan(id: "plan-1"))
        store.savePlan(makePlan(id: "plan-2"))
        controller.deletePlan(id: "plan-2")
        #expect(controller.activePlan?.id == "plan-1")
    }

    @Test @MainActor func settingStepCompleteSharedAcrossTwoObserversStaysInSync() {
        // Simulates the main window and the floating panel both holding a
        // reference to the same controller instance.
        let store = makeStore()
        let mainWindowController = WebsitePlanProgressController(store: store, activePlan: makePlan())
        let floatingPanelController = mainWindowController

        mainWindowController.setStepComplete(true, stepID: "step-1")

        #expect(floatingPanelController.activePlan?.sections[0].steps[1].isComplete == true)
    }
}
