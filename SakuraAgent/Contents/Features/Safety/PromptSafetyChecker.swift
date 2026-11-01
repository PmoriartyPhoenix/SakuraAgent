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
nonisolated protocol PromptSafetyCheckerBackend: Sendable {
    func check(text: String, ageRangeDescription: String?) async -> PromptSafetyVerdict?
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
    func check(text: String, ageRangeDescription: String?) async -> PromptSafetyVerdict? {
        if let verdict = await primaryBackend.check(text: text, ageRangeDescription: ageRangeDescription) {
            return verdict
        }
        return await fallbackBackend.check(text: text, ageRangeDescription: ageRangeDescription)
    }
}
