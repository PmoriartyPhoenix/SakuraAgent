import Foundation

/// "Auto" (default, nil) or a pinned model name; persisted across launches.
/// Backed by `UserDefaults` rather than a custom file since it's a single
/// small value with no versioning needs.
nonisolated struct ManualModelOverrideStore {
    private static let key = "SakuraAgent.ManualModelOverride"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// `nil` means "Auto (router)".
    var pinnedModelName: String? {
        defaults.string(forKey: Self.key)
    }

    func setPinnedModel(_ modelName: String?) {
        if let modelName {
            defaults.set(modelName, forKey: Self.key)
        } else {
            defaults.removeObject(forKey: Self.key)
        }
    }
}
