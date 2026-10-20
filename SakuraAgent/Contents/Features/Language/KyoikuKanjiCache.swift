import Foundation

/// Persists the kyōiku-kanji-by-grade data once fetched and validated, so
/// it only needs fetching once per install rather than on every launch,
/// and so a later launch with no network still has it. Mirrors
/// `LanguagePreferenceStore`'s `UserDefaults`-backed pattern. `nil` means
/// "never successfully fetched" — `KanjiGradeLevel.systemPromptInstruction`
/// falls back to a generic (non-data-driven) instruction in that case.
nonisolated struct KyoikuKanjiCache {
    private static let key = "SakuraAgent.KyoikuKanjiByGrade"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Grade number (1 through 6) -> that grade's own new kanji.
    var kanjiByGrade: [Int: String]? {
        guard let data = defaults.data(forKey: Self.key) else { return nil }
        guard let decoded = try? JSONDecoder().decode([String: String].self, from: data) else { return nil }
        return decoded.reduce(into: [Int: String]()) { result, entry in
            if let grade = Int(entry.key) { result[grade] = entry.value }
        }
    }

    func setKanjiByGrade(_ value: [Int: String]) {
        let stringKeyed = value.reduce(into: [String: String]()) { result, entry in
            result[String(entry.key)] = entry.value
        }
        guard let data = try? JSONEncoder().encode(stringKeyed) else { return }
        defaults.set(data, forKey: Self.key)
    }

    /// Forgets any cached data so the next `KyoikuKanjiFetcher.fetchAndCacheIfNeeded()`
    /// fetches fresh — used when the user changes the configured source in
    /// Settings, so switching sources actually takes effect at next launch
    /// rather than silently keeping the old source's cached result.
    func clear() {
        defaults.removeObject(forKey: Self.key)
    }

    /// All kanji taught by `grade` and below, concatenated in grade order —
    /// `nil` if the cache doesn't have data for every grade from 1 through
    /// `grade` (for example, nothing has been fetched yet).
    func cumulativeKanji(throughGrade grade: Int) -> String? {
        guard let byGrade = kanjiByGrade, grade >= 1 else { return nil }
        var combined = ""
        for currentGrade in 1...grade {
            guard let kanjiForGrade = byGrade[currentGrade] else { return nil }
            combined += kanjiForGrade
        }
        return combined
    }
}
