import Foundation

/// Persists whether assistant replies are read aloud as they complete,
/// mirroring `EnsembleSettingsStore`'s `UserDefaults`-backed pattern.
///
/// `@unchecked Sendable` for the same reason as its sibling stores: it's
/// held by `ReadAloudPostGenerationTask`, which (like `PostGenerationTask`
/// generally) is `Sendable`, but `UserDefaults` itself just isn't annotated
/// even though it's safe to use from any thread in practice.
nonisolated struct ReadAloudSettingsStore: @unchecked Sendable {
    private static let isEnabledKey = "SakuraAgent.ReadAloud.IsEnabled"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Whether assistant replies are spoken aloud using the system voice.
    /// Default `false` — opt-in.
    var isEnabled: Bool {
        defaults.object(forKey: Self.isEnabledKey) as? Bool ?? false
    }

    func setIsEnabled(_ value: Bool) {
        defaults.set(value, forKey: Self.isEnabledKey)
    }
}
