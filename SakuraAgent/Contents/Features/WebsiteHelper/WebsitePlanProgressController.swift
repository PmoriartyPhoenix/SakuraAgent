import Foundation
import Observation

/// The single in-memory source of truth for the active plan's progress,
/// shared by reference between the main window and the floating checklist
/// so ticks stay in sync (plan: "`WebsitePlanProgressStore` persists
/// progress per plan and is shared with the floating window"; test item:
/// "progress sync between the main and floating windows"). Every mutation
/// updates `activePlan` immediately (for any observing view) and persists
/// through `WebsitePlanProgressStore` in the same call.
@MainActor
@Observable
final class WebsitePlanProgressController {
    private(set) var activePlan: WebsitePlan?

    private let store: WebsitePlanProgressStore

    init(store: WebsitePlanProgressStore = WebsitePlanProgressStore(), activePlan: WebsitePlan? = nil) {
        self.store = store
        self.activePlan = activePlan
    }

    /// Switches which plan is active everywhere this controller is shared
    /// (plan: "picking one makes it the active plan everywhere, including
    /// the floating checklist"). Also persists it to history so a brand
    /// new import is retained immediately.
    func setActivePlan(_ plan: WebsitePlan?) {
        activePlan = plan
        if let plan {
            store.savePlan(plan)
        }
    }

    /// A no-op if there's no active plan or `stepID` isn't in it.
    func setStepComplete(_ isComplete: Bool, stepID: String) {
        guard var plan = activePlan else { return }
        var found = false
        for sectionIndex in plan.sections.indices {
            guard let stepIndex = plan.sections[sectionIndex].steps.firstIndex(where: { $0.id == stepID }) else { continue }
            plan.sections[sectionIndex].steps[stepIndex].isComplete = isComplete
            found = true
            break
        }
        guard found else { return }
        activePlan = plan
        store.setStepComplete(isComplete, stepID: stepID, planID: plan.id)
    }

    func setCurrentStep(_ stepID: String?) {
        guard var plan = activePlan else { return }
        plan.currentStepID = stepID
        activePlan = plan
        store.setCurrentStep(stepID, planID: plan.id)
    }

    /// Removes a plan from history; clears `activePlan` too if it was the
    /// one being removed.
    func deletePlan(id: String) {
        store.deletePlan(id: id)
        if activePlan?.id == id {
            activePlan = nil
        }
    }

    func allPlans() -> [WebsitePlan] {
        store.allPlans()
    }
}
