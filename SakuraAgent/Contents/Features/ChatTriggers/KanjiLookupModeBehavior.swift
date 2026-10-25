import Foundation

/// How a kanji-lookup trigger behaves differs by `AssistantMode`: general
/// modes answer directly; `homeworkHelper` (the existing "never states the
/// final answer" mode — see `AssistantModeTests.homeworkHelperSystemPromptNeverStatesFinalAnswer`)
/// teaches the *lookup method* instead, since handing over the kanji
/// outright would contradict that mode's whole premise.
///
/// Implemented by rephrasing into a normal chat turn rather than a new
/// system-prompt augmentation: `homeworkHelper`'s existing Socratic system
/// prompt already does the right thing once the question itself asks to be
/// taught the method instead of asking for the answer — no change to that
/// mode's prompt-building needed.
nonisolated enum KanjiLookupModeBehavior: Equatable {
    /// Answer directly via `ChatTriggerActionRunner`/the dictionary, shown
    /// in a popup (last-response form) or replacing the draft
    /// (specific-text form) — same as every other Chat Trigger.
    case answerDirectly
    /// Replace the draft with this rephrased question instead of running
    /// the action at all; the user reviews and sends it as an ordinary
    /// turn, same "suggest, never auto-send" rule every other banner
    /// button already follows.
    case teachLookupMethod(prompt: String)

    static func behavior(for mode: AssistantMode, lookupSubject: String) -> KanjiLookupModeBehavior {
        guard mode == .homeworkHelper else { return .answerDirectly }
        return .teachLookupMethod(prompt: teachingPrompt(for: lookupSubject))
    }

    /// Framed around the single-character case deliberately: not knowing a
    /// reading to search by is exactly the situation after drawing an
    /// unfamiliar character (the trackpad handwriting input) rather than
    /// typing it, which is precisely when radical/stroke-count lookup —
    /// not a reading-based search — is the method that actually works.
    private static func teachingPrompt(for subject: String) -> String {
        "I want to look up \(subject) in a kanji dictionary, but I don't know how to search for it. "
            + "Don't just tell me what it is — teach me how to find a character like this by its radical and stroke count."
    }
}
