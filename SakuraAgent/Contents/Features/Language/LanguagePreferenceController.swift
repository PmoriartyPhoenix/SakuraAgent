import Foundation
import Observation

/// Combines `InputLanguageDetector` and `LanguagePreferenceStore` into the
/// single source of truth the UI reads: the current `LanguagePreference`,
/// updated as the user types or picks a language manually. A manual choice
/// always wins over detection (plan: "manual choice always wins over
/// detection").
///
/// Not yet wired to a real chat session — Phase 4's mode sessions and
/// Phase 8's chat view don't exist yet — but `handleUserInput` and
/// `languageForModelPrompt` are ready for them, same as Phase 2 left
/// `ModelSelector` ready for a toolbar that didn't exist yet.
@MainActor
@Observable
final class LanguagePreferenceController {
    private(set) var preference: LanguagePreference

    private let detector: InputLanguageDetector
    private let store: LanguagePreferenceStore

    init(
        detector: InputLanguageDetector = InputLanguageDetector(),
        store: LanguagePreferenceStore = LanguagePreferenceStore()
    ) {
        self.detector = detector
        self.store = store
        self.preference = store.currentPreference()
    }

    /// The language to tell the model it's replying in, falling back to
    /// English while still `.undetermined` (plan: "pass the active language
    /// to the model as part of the system prompt").
    var languageForModelPrompt: SupportedLanguage {
        preference.resolvedLanguage ?? .english
    }

    /// Call with each new piece of user input (plan: "reply in the language
    /// of the user's latest message unless manually pinned"). No-ops when a
    /// manual language is pinned, or when `text` is too short/ambiguous to
    /// detect confidently.
    func handleUserInput(_ text: String) {
        guard case .manual = preference else {
            guard let detected = detector.detectLanguage(in: text) else { return }
            store.setLastDetectedLanguage(detected)
            preference = .automatic(detected)
            return
        }
    }

    /// `nil` returns to Auto, which falls back to the last detected
    /// language, or `.undetermined` if nothing has been detected yet.
    func selectManualLanguage(_ language: SupportedLanguage?) {
        store.setManualLanguage(language)
        preference = store.currentPreference()
    }
}
