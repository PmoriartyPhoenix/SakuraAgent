import Foundation

/// Help text and suggested prompts generated for one plan step (plan:
/// "writes the help text and suggested prompts for each step").
nonisolated struct ChecklistItemGuidance: Codable, Equatable, Sendable {
    let helpText: String
    let suggestedPrompts: [String]
}

/// Caches generated guidance per plan, step, and language (plan: "cached
/// per plan; regenerated when the language changes" — language is part of
/// the cache key, so switching languages is simply a cache miss rather
/// than needing separate invalidation logic). `UserDefaults`-backed like
/// `WebsitePlanProgressStore`.
nonisolated struct ChecklistGuidanceCacheStore {
    private static let key = "SakuraAgent.ChecklistGuidanceCache"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func cachedGuidance(planID: String, stepID: String, language: SupportedLanguage) -> ChecklistItemGuidance? {
        allEntries()[cacheKey(planID: planID, stepID: stepID, language: language)]
    }

    func setGuidance(_ guidance: ChecklistItemGuidance, planID: String, stepID: String, language: SupportedLanguage) {
        var entries = allEntries()
        entries[cacheKey(planID: planID, stepID: stepID, language: language)] = guidance
        guard let data = try? JSONEncoder().encode(entries) else { return }
        defaults.set(data, forKey: Self.key)
    }

    private func cacheKey(planID: String, stepID: String, language: SupportedLanguage) -> String {
        "\(planID)|\(stepID)|\(language.rawValue)"
    }

    private func allEntries() -> [String: ChecklistItemGuidance] {
        guard
            let data = defaults.data(forKey: Self.key),
            let entries = try? JSONDecoder().decode([String: ChecklistItemGuidance].self, from: data)
        else { return [:] }
        return entries
    }
}
