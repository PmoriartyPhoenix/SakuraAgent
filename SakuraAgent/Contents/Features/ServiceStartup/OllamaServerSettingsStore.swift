import Foundation

/// Persists the user-configurable Ollama server address across launches,
/// mirroring `LanguagePreferenceStore`'s `UserDefaults`-backed pattern.
/// Every Ollama client in this app (`OllamaServiceHealthChecker`,
/// `OllamaRouterInferenceClient`, `OllamaOneShotChatClient`,
/// `ChatRuntimeCoordinator`) defaults its own `baseURL` parameter to this
/// store's current value, so changing it once in Settings affects every
/// Ollama touchpoint without threading a new parameter through each call
/// site individually.
nonisolated struct OllamaServerSettingsStore {
    static let defaultBaseURL = URL(string: "http://localhost:11434")!
    private static let baseURLKey = "SakuraAgent.OllamaBaseURL"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var baseURL: URL {
        defaults.string(forKey: Self.baseURLKey).flatMap(URL.init(string:)) ?? Self.defaultBaseURL
    }

    func setBaseURL(_ url: URL) {
        defaults.set(url.absoluteString, forKey: Self.baseURLKey)
    }
}
