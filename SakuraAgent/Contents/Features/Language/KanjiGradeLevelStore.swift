import Foundation

/// Persists the user's chosen kanji grade-level restriction for Japanese
/// output across launches, mirroring `LanguagePreferenceStore`'s
/// `UserDefaults`-backed pattern. `nil` (no stored value) means
/// unrestricted — the common case, so nothing needs to be set on first run.
nonisolated struct KanjiGradeLevelStore {
    private static let gradeLevelKey = "SakuraAgent.KanjiGradeLevel"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var gradeLevel: KanjiGradeLevel {
        get {
            let stored = defaults.integer(forKey: Self.gradeLevelKey)
            return KanjiGradeLevel(rawValue: stored) ?? .juniorHighAndAbove
        }
        nonmutating set {
            defaults.set(newValue.rawValue, forKey: Self.gradeLevelKey)
        }
    }
}
