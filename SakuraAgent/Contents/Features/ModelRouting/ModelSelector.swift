import Foundation

/// Combines the manual override with the router: a pinned model always wins
/// (objective: "Manual override of the router"); otherwise the router decides,
/// except for very short input, which skips the router call entirely and uses
/// the mode default directly — not worth a model round-trip to classify "ok"
/// or "thanks" (plan: "Router skips itself for very short inputs").
nonisolated struct ModelSelector {
    private let router: LocalModelRouter
    private let overrideStore: ManualModelOverrideStore
    private let shortInputCharacterThreshold: Int

    init(
        router: LocalModelRouter,
        overrideStore: ManualModelOverrideStore,
        shortInputCharacterThreshold: Int = 8
    ) {
        self.router = router
        self.overrideStore = overrideStore
        self.shortInputCharacterThreshold = shortInputCharacterThreshold
    }

    func selectModel(
        for question: String,
        mode: String,
        language: String,
        installedModelNames: [String],
        fallbackModelName: String
    ) async -> RouterDecision {
        if let pinned = overrideStore.pinnedModelName {
            return RouterDecision(modelName: pinned, reason: "Pinned by you.", needsWeb: false)
        }

        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > shortInputCharacterThreshold else {
            return RouterDecision(modelName: fallbackModelName, reason: "Input too short to route; using the mode default.", needsWeb: false)
        }

        return await router.route(
            question: question,
            mode: mode,
            language: language,
            installedModelNames: installedModelNames,
            fallbackModelName: fallbackModelName
        )
    }
}
