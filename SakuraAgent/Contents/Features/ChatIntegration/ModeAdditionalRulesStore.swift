import Foundation

/// Persists one free-text "additional rules" addition per `AssistantMode`
/// — `UserDefaults`-backed, mirroring `ResponseToneSettingsStore`'s
/// per-mode key pattern. Unlike `ChatGenerationSettingsStore.customSystemPromptAddition`
/// (one global addition, applied to every mode, never safety-checked),
/// text saved here is specific to one mode and only ever persisted after
/// passing `PromptSafetyChecker` — see `SakuraAgentSettingsView`'s Modes
/// section, the only writer.
nonisolated struct ModeAdditionalRulesStore {
    private static let rulesKeyPrefix = "SakuraAgent.ModeAdditionalRules."

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Empty string when nothing's been set for `mode`.
    func rules(for mode: AssistantMode) -> String {
        defaults.string(forKey: Self.rulesKeyPrefix + mode.rawValue) ?? ""
    }

    func setRules(_ rules: String, for mode: AssistantMode) {
        let trimmed = rules.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            defaults.removeObject(forKey: Self.rulesKeyPrefix + mode.rawValue)
        } else {
            defaults.set(trimmed, forKey: Self.rulesKeyPrefix + mode.rawValue)
        }
    }
}
