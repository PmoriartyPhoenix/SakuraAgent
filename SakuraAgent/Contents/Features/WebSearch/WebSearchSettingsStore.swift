import Foundation

/// Persists the per-mode web-search on/off setting (plan: "on/off setting
/// per mode"; Homework Helper's is the plan's "a parent setting can switch
/// search off for this mode") and which engines/categories to use. The
/// SearXNG instance itself is no longer user-configurable — it's a private
/// child process this app manages (see `SearxngServiceController`), reached
/// over a Unix socket rather than a stored base URL. `UserDefaults`-backed
/// like the other small `*Store` types.
///
/// `@unchecked Sendable`: `UserDefaults` is documented thread-safe but
/// isn't itself annotated `Sendable` in this SDK — same reasoning as
/// `NLEmbeddingBackend`'s own `@unchecked Sendable`. Needed so this type
/// can be read from a `nonisolated` context (e.g.
/// `CategorizedWebSearchToolSource.resolve`) without every call site
/// needing its own isolation workaround.
nonisolated struct WebSearchSettingsStore: @unchecked Sendable {
    private static let enabledKeyPrefix = "SakuraAgent.WebSearchEnabled."
    private static let selectedEnginesKey = "SakuraAgent.WebSearchSelectedEngines"
    private static let hintedCategoriesKey = "SakuraAgent.WebSearchHintedCategories"
    private static let blockedCategoriesKey = "SakuraAgent.WebSearchBlockedCategories"
    private static let japanSearchEnabledKey = "SakuraAgent.WebSearchJapanSearchEnabled"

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

    /// Which engines (by name, as the SearXNG instance itself reports them
    /// — see `SearxngConfigClient`) to combine results from, sent as
    /// SearXNG's `engines` query parameter. Empty means no override — the
    /// SearXNG instance's own default engine set applies, same "nothing
    /// chosen yet" fallback shape as `searxngBaseURL`. Takes precedence
    /// over `hintedCategories`/the model's chosen category when non-empty
    /// — see `CategoryResolutionPolicy`.
    var selectedEngines: Set<String> {
        guard let stored = defaults.array(forKey: Self.selectedEnginesKey) as? [String] else { return [] }
        return Set(stored)
    }

    func setSelectedEngines(_ engines: Set<String>) {
        defaults.set(Array(engines), forKey: Self.selectedEnginesKey)
    }

    /// The default category used when the model's `search_web` call doesn't
    /// specify one itself — a hint, not a restriction: the model may still
    /// ask for a different, unblocked category. See
    /// `CategoryResolutionPolicy`.
    var hintedCategories: Set<String> {
        guard let stored = defaults.array(forKey: Self.hintedCategoriesKey) as? [String] else { return [] }
        return Set(stored)
    }

    func setHintedCategories(_ categories: Set<String>) {
        defaults.set(Array(categories), forKey: Self.hintedCategoriesKey)
    }

    /// Categories the model is never allowed to search in, regardless of
    /// what it asks for or what's hinted — this always wins over both.
    var blockedCategories: Set<String> {
        guard let stored = defaults.array(forKey: Self.blockedCategoriesKey) as? [String] else { return [] }
        return Set(stored)
    }

    func setBlockedCategories(_ categories: Set<String>) {
        defaults.set(Array(categories), forKey: Self.blockedCategoriesKey)
    }

    /// Whether `search_web` also queries Japan Search (jpsearch.go.jp)
    /// alongside SearXNG — an additional source, not a SearXNG engine, so
    /// it's a separate toggle rather than a `SearchEngineCatalog` entry.
    var isJapanSearchEnabled: Bool {
        defaults.object(forKey: Self.japanSearchEnabledKey) as? Bool ?? false
    }

    func setJapanSearchEnabled(_ isEnabled: Bool) {
        defaults.set(isEnabled, forKey: Self.japanSearchEnabledKey)
    }
}
