import Foundation

/// One task-list item parsed from an uploaded plan (plan: "Model the plan
/// as sections and `WebsitePlanStep` items, each with a tick state").
nonisolated struct WebsitePlanStep: Identifiable, Equatable, Sendable, Codable {
    let id: String
    let title: String
    var isComplete: Bool = false
    /// Set once the user or the assistant has begun the step. Optional so plans saved before
    /// it existed still decode.
    var isStarted: Bool?
}

/// Where a step stands, for the Guide panel's In Progress / Upcoming / Completed groups.
nonisolated enum WebsitePlanStepStatus: Equatable, Sendable {
    case notStarted
    case inProgress
    case completed
}

/// One heading-delimited section of an uploaded plan, holding the steps
/// under it.
nonisolated struct WebsitePlanSection: Identifiable, Equatable, Sendable, Codable {
    let id: String
    let title: String
    var steps: [WebsitePlanStep]

    var completedStepCount: Int {
        steps.count { $0.isComplete }
    }

    /// `0` for a section with no steps.
    var percentComplete: Double {
        steps.isEmpty ? 0 : Double(completedStepCount) / Double(steps.count)
    }
}

/// A parsed `.md` plan, kept in `WebsitePlanProgressStore`'s history keyed
/// by `id` (plan: "every uploaded plan is kept, not just the most recent
/// one... keyed by a stable plan ID").
nonisolated struct WebsitePlan: Identifiable, Equatable, Sendable, Codable {
    let id: String
    let fileName: String
    let importDate: Date
    var sections: [WebsitePlanSection]
    var currentStepID: String?
}

// `nonisolated`: these are plain value computations, used off the main actor (the plan file loader).
nonisolated extension WebsitePlan {
    var allSteps: [WebsitePlanStep] {
        sections.flatMap(\.steps)
    }

    var totalStepCount: Int {
        allSteps.count
    }

    var completedStepCount: Int {
        allSteps.count { $0.isComplete }
    }

    /// `0` when there are no steps, rather than dividing by zero.
    var percentComplete: Double {
        guard totalStepCount > 0 else { return 0 }
        return Double(completedStepCount) / Double(totalStepCount)
    }

    var currentStep: WebsitePlanStep? {
        guard let currentStepID else { return nil }
        return allSteps.first { $0.id == currentStepID }
    }

    /// Done wins over everything; otherwise a step is in progress once it was started or is the
    /// current one, and upcoming until then.
    func status(of step: WebsitePlanStep) -> WebsitePlanStepStatus {
        if step.isComplete { return .completed }
        if step.isStarted == true || step.id == currentStepID { return .inProgress }
        return .notStarted
    }

    func steps(with status: WebsitePlanStepStatus) -> [WebsitePlanStep] {
        allSteps.filter { self.status(of: $0) == status }
    }

    func sectionTitle(containing stepID: String) -> String? {
        sections.first { $0.steps.contains { $0.id == stepID } }?.title
    }

    /// The first unfinished step after `stepID` in plan order, wrapping to the start; `nil` when
    /// everything else is done.
    func nextIncompleteStep(after stepID: String?) -> WebsitePlanStep? {
        let steps = allSteps
        let startIndex = stepID.flatMap { id in steps.firstIndex { $0.id == id } }.map { $0 + 1 } ?? 0
        let ordered = steps[startIndex...] + steps[..<startIndex]
        return ordered.first { !$0.isComplete && $0.id != stepID }
    }

    /// Finds a step the way the model names one: by id, else by title (exact, then a single
    /// partial match), ignoring case.
    func step(matching reference: String) -> WebsitePlanStep? {
        let query = reference.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return nil }
        let steps = allSteps
        if let byID = steps.first(where: { $0.id.lowercased() == query }) { return byID }
        if let exact = steps.first(where: { $0.title.lowercased() == query }) { return exact }
        let partial = steps.filter { $0.title.lowercased().contains(query) }
        return partial.count == 1 ? partial[0] : nil
    }
}
