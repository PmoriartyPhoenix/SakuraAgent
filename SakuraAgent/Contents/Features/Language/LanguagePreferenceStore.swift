import Foundation

/// The two languages SakuraAgent understands (plan: "Japanese and English
/// input with auto-detect and manual selector").
nonisolated enum SupportedLanguage: String, Equatable, Sendable, CaseIterable {
    case japanese = "ja"
    case english = "en"

    /// The language's name in itself, so it is recognisable whatever language the app is showing.
    var nativeName: String {
        switch self {
        case .japanese: return "日本語"
        case .english: return "English"
        }
    }
}

/// Current language state. `.manual` always wins over detection (objective:
/// "manual selector overrides it"); `.automatic` holds the last language
/// `InputLanguageDetector` resolved from user input; `.undetermined` is the
/// startup state before any input has been seen or a manual choice made —
/// it's what drives `BilingualTitleFadeView`'s cross-fade loop.
nonisolated enum LanguagePreference: Equatable, Sendable {
    case undetermined
    case automatic(SupportedLanguage)
    case manual(SupportedLanguage)

    /// The language to actually use right now, if one is resolved.
    var resolvedLanguage: SupportedLanguage? {
        switch self {
        case .undetermined:
            return nil
        case .automatic(let language), .manual(let language):
            return language
        }
    }
}

/// Persists the user's language preference across launches. Mirrors
/// `ManualModelOverrideStore`'s `UserDefaults`-backed pattern: a couple of
/// small values with no versioning needs.
nonisolated struct LanguagePreferenceStore {
    private static let manualLanguageKey = "SakuraAgent.ManualLanguage"
    private static let lastDetectedLanguageKey = "SakuraAgent.LastDetectedLanguage"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// `nil` means no manual choice has been made ("Auto").
    var manualLanguage: SupportedLanguage? {
        defaults.string(forKey: Self.manualLanguageKey).flatMap(SupportedLanguage.init(rawValue:))
    }

    func setManualLanguage(_ language: SupportedLanguage?) {
        if let language {
            defaults.set(language.rawValue, forKey: Self.manualLanguageKey)
        } else {
            defaults.removeObject(forKey: Self.manualLanguageKey)
        }
    }

    /// The last language automatically detected from user input, persisted
    /// so the app doesn't reopen in `.undetermined` (and restart the fading
    /// title) on every launch once a language has ever been resolved.
    var lastDetectedLanguage: SupportedLanguage? {
        defaults.string(forKey: Self.lastDetectedLanguageKey).flatMap(SupportedLanguage.init(rawValue:))
    }

    func setLastDetectedLanguage(_ language: SupportedLanguage?) {
        if let language {
            defaults.set(language.rawValue, forKey: Self.lastDetectedLanguageKey)
        } else {
            defaults.removeObject(forKey: Self.lastDetectedLanguageKey)
        }
    }

    /// Combines the manual choice with the last detected language into the
    /// current preference: manual always wins (plan: "manual choice always
    /// wins over detection"); otherwise the last detection, if any;
    /// otherwise `.undetermined`.
    func currentPreference() -> LanguagePreference {
        if let manualLanguage {
            return .manual(manualLanguage)
        }
        if let lastDetectedLanguage {
            return .automatic(lastDetectedLanguage)
        }
        return .undetermined
    }
}
