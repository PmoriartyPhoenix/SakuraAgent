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
    /// What the app's visible text follows; kept in step with `preference`.
    private let appLanguage: AppLanguage

    init(
        detector: InputLanguageDetector = InputLanguageDetector(),
        store: LanguagePreferenceStore = LanguagePreferenceStore(),
        appLanguage: AppLanguage = .shared
    ) {
        self.detector = detector
        self.store = store
        self.appLanguage = appLanguage
        self.preference = store.currentPreference()
        appLanguage.set(preference.resolvedLanguage)
    }

    /// Every preference change goes through here so the app's visible language always matches it.
    private func update(_ newPreference: LanguagePreference) {
        preference = newPreference
        appLanguage.set(newPreference.resolvedLanguage)
    }

    /// The language to tell the model it's replying in, falling back to
    /// English while still `.undetermined` (plan: "pass the active language
    /// to the model as part of the system prompt").
    var languageForModelPrompt: SupportedLanguage {
        preference.resolvedLanguage ?? .english
    }

    /// Call with each new piece of user input (plan: "reply in the language of the user's latest
    /// message"). No-ops when `text` is too short or ambiguous to detect confidently.
    ///
    /// A language that was pinned (by the picker, or by asking the assistant for it) holds while the
    /// user keeps writing in the same language. As soon as they write in a different one — different
    /// from the last language detected, or from the pinned one if nothing has been detected yet —
    /// the app follows them and the pin is released.
    func handleUserInput(_ text: String) {
        guard let detected = detector.detectLanguage(in: text) else { return }
        let previouslyDetected = store.lastDetectedLanguage
        store.setLastDetectedLanguage(detected)
        if case .manual(let pinned) = preference {
            let referenceLanguage = previouslyDetected ?? pinned
            guard detected != referenceLanguage else { return }
            store.setManualLanguage(nil)
        }
        update(.automatic(detected))
    }

    /// `nil` returns to Auto, which falls back to the last detected
    /// language, or `.undetermined` if nothing has been detected yet.
    func selectManualLanguage(_ language: SupportedLanguage?) {
        store.setManualLanguage(language)
        update(store.currentPreference())
    }
}
