import Foundation

/// Which Ollama server the app talks to.
nonisolated enum OllamaServerMode: String, CaseIterable, Sendable {
    /// The app downloads, runs and stops its own private Ollama, entirely
    /// inside the signed-in user's own folders. Needs no Homebrew and no
    /// separate install, and works the same for every user account on the Mac.
    case builtIn
    /// The user runs Ollama themselves (on this Mac or another machine) and
    /// the app only connects to the address saved in Settings.
    case external
}

/// Persists the Ollama server choice across launches, mirroring
/// `LanguagePreferenceStore`'s `UserDefaults`-backed pattern.
/// Every Ollama client in this app (`OllamaServiceHealthChecker`,
/// `OllamaRouterInferenceClient`, `OllamaOneShotChatClient`,
/// `ChatRuntimeCoordinator`) defaults its own `baseURL` parameter to this
/// store's current value, so changing it once in Settings affects every
/// Ollama touchpoint without threading a new parameter through each call
/// site individually.
nonisolated struct OllamaServerSettingsStore {
    static let defaultBaseURL = URL(string: "http://localhost:11434")!
    private static let baseURLKey = "SakuraAgent.OllamaBaseURL"
    private static let modeKey = "SakuraAgent.OllamaServerMode"

    private let defaults: UserDefaults
    /// Fixed address for tests; normally `nil`, so the address is read fresh
    /// each time (it depends on the port chosen at launch).
    private let builtInServerURLOverride: URL?

    init(defaults: UserDefaults = .standard, builtInServerURL: URL? = nil) {
        self.defaults = defaults
        self.builtInServerURLOverride = builtInServerURL
    }

    /// The chosen mode. A new install uses the built-in server; someone who
    /// saved their own server address before modes existed keeps using it.
    var mode: OllamaServerMode {
        if let stored = defaults.string(forKey: Self.modeKey), let mode = OllamaServerMode(rawValue: stored) {
            return mode
        }
        return defaults.string(forKey: Self.baseURLKey) == nil ? .builtIn : .external
    }

    func setMode(_ mode: OllamaServerMode) {
        defaults.set(mode.rawValue, forKey: Self.modeKey)
    }

    /// The address every Ollama client uses right now: the app's own private
    /// server in built-in mode, otherwise the saved external address.
    var baseURL: URL {
        switch mode {
        case .builtIn: return builtInServerURLOverride ?? EmbeddedOllamaPaths().serverURL
        case .external: return externalBaseURL
        }
    }

    /// The address saved for an external server (shown in Settings even
    /// while the built-in server is active).
    var externalBaseURL: URL {
        defaults.string(forKey: Self.baseURLKey).flatMap(URL.init(string:)) ?? Self.defaultBaseURL
    }

    func setBaseURL(_ url: URL) {
        defaults.set(url.absoluteString, forKey: Self.baseURLKey)
    }
}
