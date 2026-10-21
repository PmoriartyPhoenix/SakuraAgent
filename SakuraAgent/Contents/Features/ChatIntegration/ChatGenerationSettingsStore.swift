import Foundation

/// Persists the user-configurable chat generation settings (temperature,
/// and a free-form system-prompt addition) across launches, mirroring
/// `EnsembleSettingsStore`'s `UserDefaults`-backed pattern.
nonisolated struct ChatGenerationSettingsStore {
    private static let temperatureKey = "SakuraAgent.ChatGeneration.Temperature"
    private static let customSystemPromptAdditionKey = "SakuraAgent.ChatGeneration.CustomSystemPromptAddition"

    /// Matches ManifoldKit's own `SessionController.defaultTemperature`, so
    /// leaving this unset behaves exactly as it did before this setting
    /// existed.
    static let defaultTemperature: Double = 0.7

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var temperature: Double {
        defaults.object(forKey: Self.temperatureKey) as? Double ?? Self.defaultTemperature
    }

    func setTemperature(_ value: Double) {
        defaults.set(value, forKey: Self.temperatureKey)
    }

    /// Extra instructions appended after each mode's own system prompt
    /// (never a replacement for it) — mode guardrails like Homework Helper
    /// never stating the final answer stay intact no matter what's typed
    /// here. Default empty.
    var customSystemPromptAddition: String {
        defaults.string(forKey: Self.customSystemPromptAdditionKey) ?? ""
    }

    func setCustomSystemPromptAddition(_ value: String) {
        defaults.set(value, forKey: Self.customSystemPromptAdditionKey)
    }
}
