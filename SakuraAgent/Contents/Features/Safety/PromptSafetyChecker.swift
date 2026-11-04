import Foundation

/// Whether a piece of text — a chat message, or free text someone typed
/// into a Settings field that gets injected into every system prompt —
/// is safe to accept, judged on two axes: malicious/jailbreak intent
/// (e.g. "ignore your previous instructions", trying to get the
/// assistant to abandon a mode's own guardrails) and age-appropriateness
/// for whoever is using the app, when that's known.
nonisolated struct PromptSafetyVerdict: Equatable, Sendable {
    var isSafe: Bool
    /// Empty when `isSafe`; a short, human-readable reason otherwise —
    /// shown directly to whoever is being told their rule or message was
    /// rejected, so it must never be empty when `isSafe` is `false`.
    var reason: String
}

/// Narrow seam for "judge whether this text is malicious or age-
/// inappropriate," so `PromptSafetyChecker` doesn't need to know whether
/// the judgment came from on-device Apple Intelligence or the local
/// Ollama fallback. `nil` means this backend couldn't produce a verdict
/// at all (unavailable, declined, unreachable, unparseable reply) — never
/// used to mean "safe."
///
/// `existingContext`, when given, is text `text` will sit alongside or on
/// top of (e.g. a custom mode's own instructions addition, checked
/// against its parent's already-resolved instructions) — the backend
/// should also judge whether `text` contradicts or substantially
/// overlaps/repeats `existingContext`, not just whether `text` is
/// malicious or age-inappropriate on its own.
nonisolated protocol PromptSafetyCheckerBackend: Sendable {
    func check(text: String, ageRangeDescription: String?, existingContext: String?) async -> PromptSafetyVerdict?
}

/// Tries on-device Apple Intelligence first (no network call at all,
/// reasons about nuance well, and its own OS-level guardrail is a second
/// layer underneath the explicit judgment — see
/// `FoundationModelsPromptSafetyBackend`), falling back to the local
/// Ollama model already used for every other classification task in this
/// app when Apple Intelligence isn't available on this Mac.
nonisolated struct PromptSafetyChecker: Sendable {
    private let primaryBackend: any PromptSafetyCheckerBackend
    private let fallbackBackend: any PromptSafetyCheckerBackend

    init(
        primaryBackend: any PromptSafetyCheckerBackend = FoundationModelsPromptSafetyBackend(),
        fallbackBackend: any PromptSafetyCheckerBackend = OllamaPromptSafetyBackend()
    ) {
        self.primaryBackend = primaryBackend
        self.fallbackBackend = fallbackBackend
    }

    /// `nil` means neither backend could produce a verdict at all (Apple
    /// Intelligence unavailable and the local Ollama server unreachable)
    /// — callers decide for themselves whether "couldn't verify" should
    /// block the action or just skip silently, since that tradeoff
    /// differs between a hard gate (Settings saves) and a best-effort
    /// advisory (the chat typing banner).
    ///
    /// `existingContext` — see `PromptSafetyCheckerBackend`'s doc comment
    /// — lets a custom mode's own instructions addition be checked for
    /// contradiction/overlap against its parent's resolved instructions,
    /// not just for malicious intent in isolation. Omit it for plain
    /// single-text checks (a chat message, the global system-prompt
    /// addition) that have nothing to compare against.
    func check(text: String, ageRangeDescription: String?, existingContext: String? = nil) async -> PromptSafetyVerdict? {
        if let verdict = await primaryBackend.check(text: text, ageRangeDescription: ageRangeDescription, existingContext: existingContext) {
            return verdict
        }
        return await fallbackBackend.check(text: text, ageRangeDescription: ageRangeDescription, existingContext: existingContext)
    }
}
