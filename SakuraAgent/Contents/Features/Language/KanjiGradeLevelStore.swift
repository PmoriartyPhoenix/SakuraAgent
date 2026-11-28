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

    /// What the user picked in Settings → Grade level (kanji and math).
    var setting: GradeLevelSetting {
        get { GradeLevelSetting(rawValue: defaults.integer(forKey: Self.gradeLevelKey)) ?? .allLevels }
        nonmutating set { defaults.set(newValue.rawValue, forKey: Self.gradeLevelKey) }
    }

    /// The kanji limit the setting gives on its own. `.auto` has none until
    /// the student types some kanji, so it reads as unrestricted here.
    var gradeLevel: KanjiGradeLevel {
        get { setting.kanjiGrade ?? .juniorHighAndAbove }
        nonmutating set {
            defaults.set(newValue.rawValue, forKey: Self.gradeLevelKey)
        }
    }
}
