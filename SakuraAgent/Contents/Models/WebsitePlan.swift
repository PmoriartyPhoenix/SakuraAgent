import Foundation

/// One task-list item parsed from an uploaded plan (plan: "Model the plan
/// as sections and `WebsitePlanStep` items, each with a tick state").
nonisolated struct WebsitePlanStep: Identifiable, Equatable, Sendable, Codable {
    let id: String
    let title: String
    var isComplete: Bool = false
}

/// One heading-delimited section of an uploaded plan, holding the steps
/// under it.
nonisolated struct WebsitePlanSection: Identifiable, Equatable, Sendable, Codable {
    let id: String
    let title: String
    var steps: [WebsitePlanStep]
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
}
