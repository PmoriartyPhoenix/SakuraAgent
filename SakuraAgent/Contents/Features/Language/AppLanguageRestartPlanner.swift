import Foundation

/// Decides whether switching the app's language needs a restart, and stores the
/// system-level language override that makes menus, system dialogs and other
/// text outside the app's own strings follow it on the next launch.
///
/// The app's own text switches live (see `AppLanguage`), so a restart is only
/// needed for full coverage: the language macOS itself uses for this app is
/// fixed when the app starts.
nonisolated struct AppLanguageRestartPlanner {
    /// The key macOS reads at launch to choose this app's language.
    static let appleLanguagesKey = "AppleLanguages"

    private let defaults: UserDefaults
    /// The language macOS chose for this app when it started (for example `ja`).
    private let launchLanguageCode: String
    /// The language of the Mac's own settings (for example `en`).
    private let systemLanguageCode: String

    init(
        defaults: UserDefaults = .standard,
        launchLanguageCode: String = Bundle.main.preferredLocalizations.first ?? "en",
        systemLanguageCode: String = Locale.preferredLanguages.first.map { Locale(identifier: $0).language.languageCode?.identifier ?? "en" } ?? "en"
    ) {
        self.defaults = defaults
        self.launchLanguageCode = launchLanguageCode
        self.systemLanguageCode = systemLanguageCode
    }

    /// `true` when the language macOS applies to this app differs from the one
    /// now chosen. `nil` means Auto, which means following the system language.
    func needsRestart(forSelection selection: SupportedLanguage?) -> Bool {
        let targetCode = selection?.rawValue ?? systemLanguageCode
        return targetCode != launchLanguageCode
    }

    /// Makes the next launch use `selection`; `nil` removes the override so the
    /// app follows the system language again.
    func applyForNextLaunch(selection: SupportedLanguage?) {
        if let selection {
            defaults.set([selection.rawValue], forKey: Self.appleLanguagesKey)
        } else {
            defaults.removeObject(forKey: Self.appleLanguagesKey)
        }
    }
}
