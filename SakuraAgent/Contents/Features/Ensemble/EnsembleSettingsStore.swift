import Foundation

/// Persists the user-configurable Ensemble (second-model answer
/// verification) settings across launches, mirroring
/// `OllamaServerSettingsStore`'s `UserDefaults`-backed pattern.
///
/// Explicitly `@unchecked Sendable` — unlike its sibling stores (which
/// omit any Sendable declaration since declaring plain `Sendable` makes
/// the compiler try, and fail, to verify `UserDefaults`'s own Sendability),
/// this store is held as a stored property on `AnswerVerificationPostGenerationTask`,
/// which conforms to ManifoldKit's `PostGenerationTask: Sendable` — a real
/// requirement this type must satisfy, not just a style preference.
/// `UserDefaults` is safe to use from any thread in practice; Foundation
/// just hasn't annotated it, hence `@unchecked`.
nonisolated struct EnsembleSettingsStore: @unchecked Sendable {
    private static let isEnabledKey = "SakuraAgent.Ensemble.IsEnabled"
    private static let isThinkingVisibleKey = "SakuraAgent.Ensemble.IsThinkingVisible"
    private static let panelModelCountKey = "SakuraAgent.Ensemble.PanelModelCount"
    /// The panel always fields at least this many agents (when that many
    /// exist). There's no fixed upper bound: the practical maximum is every
    /// configured model (local and cloud) plus the web agent, which the
    /// settings UI computes from what's available.
    static let minimumPanelAgentCount = 3
    static let defaultPanelModelCount = 3

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Whether a second model double-checks each answer before it's treated
    /// as final. Default `true` — on by default across every mode.
    var isEnabled: Bool {
        defaults.object(forKey: Self.isEnabledKey) as? Bool ?? true
    }

    func setIsEnabled(_ value: Bool) {
        defaults.set(value, forKey: Self.isEnabledKey)
    }

    /// Whether Ensemble's muted status text ("Checking math...", "Verifying
    /// with a second model...") is shown while it works, versus a bare
    /// spinner. Default `true`.
    var isThinkingVisible: Bool {
        defaults.object(forKey: Self.isThinkingVisibleKey) as? Bool ?? true
    }

    func setIsThinkingVisible(_ value: Bool) {
        defaults.set(value, forKey: Self.isThinkingVisibleKey)
    }

    /// How many agents answer each question on the Ensemble panel: local
    /// models, cloud models and the web agent all count (the math and image
    /// agents are separate and don't). At least `minimumPanelAgentCount`;
    /// default 3.
    var panelModelCount: Int {
        let stored = defaults.object(forKey: Self.panelModelCountKey) as? Int ?? Self.defaultPanelModelCount
        return max(stored, Self.minimumPanelAgentCount)
    }

    func setPanelModelCount(_ value: Int) {
        defaults.set(max(value, Self.minimumPanelAgentCount), forKey: Self.panelModelCountKey)
    }
}
