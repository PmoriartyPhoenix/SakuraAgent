import Foundation

/// Persists the per-mode web-search on/off setting (plan: "on/off setting
/// per mode"; Homework Helper's is the plan's "a parent setting can switch
/// search off for this mode") and the self-hosted SearXNG base URL.
/// `UserDefaults`-backed like the other small `*Store` types.
nonisolated struct WebSearchSettingsStore {
    private static let enabledKeyPrefix = "SakuraAgent.WebSearchEnabled."
    private static let baseURLKey = "SakuraAgent.SearxngBaseURL"
    private static let defaultBaseURL = URL(string: "http://localhost:8080")!

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Falls back to `AssistantMode.isWebSearchEnabledByDefault` until the
    /// user (or, for Homework Helper, a parent) explicitly sets it.
    func isEnabled(for mode: AssistantMode) -> Bool {
        guard let stored = defaults.object(forKey: Self.enabledKeyPrefix + mode.rawValue) as? Bool else {
            return mode.isWebSearchEnabledByDefault
        }
        return stored
    }

    func setEnabled(_ isEnabled: Bool, for mode: AssistantMode) {
        defaults.set(isEnabled, forKey: Self.enabledKeyPrefix + mode.rawValue)
    }

    var searxngBaseURL: URL {
        guard
            let stored = defaults.string(forKey: Self.baseURLKey),
            let url = URL(string: stored)
        else { return Self.defaultBaseURL }
        return url
    }

    func setSearxngBaseURL(_ url: URL) {
        defaults.set(url.absoluteString, forKey: Self.baseURLKey)
    }
}
