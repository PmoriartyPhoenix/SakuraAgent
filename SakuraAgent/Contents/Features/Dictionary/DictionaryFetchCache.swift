import Foundation

/// Tracks which EDRDG datasets have been fetched, when, and which opt-in
/// ones the user has enabled — `UserDefaults`-backed, mirrors
/// `KyoikuKanjiCache`'s "fetch once per install, re-check periodically"
/// shape.
nonisolated struct DictionaryFetchCache {
    private static let enabledKey = "SakuraAgent.Dictionary.EnabledSources"
    private static func lastFetchedKey(_ source: DictionarySource) -> String {
        "SakuraAgent.Dictionary.LastFetched.\(source.rawValue)"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// JMdict is always enabled (the non-removable default); JMnedict and
    /// KANJIDIC2 are opt-in and start disabled.
    func isEnabled(_ source: DictionarySource) -> Bool {
        if source == .jmdict { return true }
        let enabled = defaults.array(forKey: Self.enabledKey) as? [String] ?? []
        return enabled.contains(source.rawValue)
    }

    func setEnabled(_ enabled: Bool, for source: DictionarySource) {
        guard source != .jmdict else { return } // never removable
        var current = Set(defaults.array(forKey: Self.enabledKey) as? [String] ?? [])
        if enabled {
            current.insert(source.rawValue)
        } else {
            current.remove(source.rawValue)
            defaults.removeObject(forKey: Self.lastFetchedKey(source))
        }
        defaults.set(Array(current), forKey: Self.enabledKey)
    }

    func lastFetchedDate(for source: DictionarySource) -> Date? {
        defaults.object(forKey: Self.lastFetchedKey(source)) as? Date
    }

    func setLastFetchedDate(_ date: Date, for source: DictionarySource) {
        defaults.set(date, forKey: Self.lastFetchedKey(source))
    }

    /// A week between automatic re-checks — EDRDG regenerates these files
    /// far more often than that, but there's no cheap "has it actually
    /// changed" signal to check first, so this just bounds how often a
    /// multi-MB re-download happens on its own.
    func isDue(for source: DictionarySource, now: Date = Date()) -> Bool {
        guard let lastFetched = lastFetchedDate(for: source) else { return true }
        return now.timeIntervalSince(lastFetched) > 7 * 24 * 60 * 60
    }
}
