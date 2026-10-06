import Foundation

/// Persists every uploaded plan's content and tick progress across
/// launches, keyed by `WebsitePlan.id` (plan: "every uploaded plan is
/// kept, not just the most recent one"). `UserDefaults`-backed like
/// `ManualModelOverrideStore`/`LanguagePreferenceStore`, but stores a
/// JSON-encoded array since the value here is structured, not a single
/// scalar.
nonisolated struct WebsitePlanProgressStore {
    private static let key = "SakuraAgent.WebsitePlanHistory"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// All retained plans, most recently imported first.
    func allPlans() -> [WebsitePlan] {
        guard
            let data = defaults.data(forKey: Self.key),
            let plans = try? JSONDecoder().decode([WebsitePlan].self, from: data)
        else { return [] }
        return plans.sorted { $0.importDate > $1.importDate }
    }

    func plan(id: String) -> WebsitePlan? {
        allPlans().first { $0.id == id }
    }

    /// Adds a newly imported plan to the history, replacing any existing
    /// entry with the same plan ID.
    func savePlan(_ plan: WebsitePlan) {
        var plans = allPlans()
        plans.removeAll { $0.id == plan.id }
        plans.append(plan)
        persist(plans)
    }

    /// A no-op if `planID` or `stepID` isn't found.
    func setStepComplete(_ isComplete: Bool, stepID: String, planID: String) {
        var plans = allPlans()
        guard let planIndex = plans.firstIndex(where: { $0.id == planID }) else { return }
        for sectionIndex in plans[planIndex].sections.indices {
            guard let stepIndex = plans[planIndex].sections[sectionIndex].steps.firstIndex(where: { $0.id == stepID }) else { continue }
            plans[planIndex].sections[sectionIndex].steps[stepIndex].isComplete = isComplete
            persist(plans)
            return
        }
    }

    /// A no-op if `planID` isn't found.
    func setCurrentStep(_ stepID: String?, planID: String) {
        var plans = allPlans()
        guard let planIndex = plans.firstIndex(where: { $0.id == planID }) else { return }
        plans[planIndex].currentStepID = stepID
        persist(plans)
    }

    /// Removes only the named plan; every other retained plan is untouched.
    func deletePlan(id: String) {
        persist(allPlans().filter { $0.id != id })
    }

    private func persist(_ plans: [WebsitePlan]) {
        guard let data = try? JSONEncoder().encode(plans) else { return }
        defaults.set(data, forKey: Self.key)
    }
}
