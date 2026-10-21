import Foundation

/// Persists the user-configurable primary kyōiku-kanji-by-grade source URL
/// across launches, mirroring `OllamaServerSettingsStore`'s pattern.
///
/// Default is MEXT's own curriculum-guideline page (文部科学省) — confirmed
/// via web search to be both the correct current URL and to list the exact
/// official 2017-revision table (1026 kanji: 80/160/200/202/193/191 by
/// grade), resolving an earlier discrepancy found when this feature was
/// first built. `KyoikuKanjiFetcher.secondarySourceGradeURLs` (kanjiapi.dev)
/// stay fixed and un-configurable — they're only ever a fallback for when
/// the configured primary source can't be fetched or parsed.
nonisolated struct KyoikuKanjiSourceSettingsStore {
    static let defaultPrimaryURL = URL(string: "https://www.mext.go.jp/a_menu/shotou/cs/1319951.htm")!
    private static let primaryURLKey = "SakuraAgent.KyoikuKanjiPrimarySourceURL"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var primaryURL: URL {
        defaults.string(forKey: Self.primaryURLKey).flatMap(URL.init(string:)) ?? Self.defaultPrimaryURL
    }

    func setPrimaryURL(_ url: URL) {
        defaults.set(url.absoluteString, forKey: Self.primaryURLKey)
    }
}
