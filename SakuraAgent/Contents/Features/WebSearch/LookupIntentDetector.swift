import Foundation

/// How strongly a user message reads as "this can be answered by looking it
/// up on the web".
nonisolated enum LookupIntent: Equatable, Sendable {
    /// Nothing about the message suggests a web lookup.
    case none
    /// A question the web could help answer (what something looks like, a
    /// recipe, how to do something, where something is).
    case suggestsLookup
    /// The user explicitly asked for a lookup ("look this up for me").
    case explicitLookup
}

/// Classifies a user message by simple phrase matching, so
/// `LookupAugmentationPostGenerationTask` can decide whether to enrich an
/// answer with web results. Deliberately a cheap, deterministic heuristic
/// (no model call) — a missed match only means no extra results are
/// gathered, and a false match only gathers extra results the user never
/// has to open.
nonisolated struct LookupIntentDetector: Sendable {
    private static let explicitLookupPhrases = [
        "look this up", "look that up", "look it up", "look up", "search for", "search the web",
        "search online", "google", "find online", "find out online",
        "調べて", "検索して", "ネットで探", "ググ",
    ]

    private static let suggestsLookupPhrases = [
        "what does", "what do", "look like", "looks like", "how to", "how do i", "how can i",
        "recipe", "where is", "where can i", "where are", "who is", "what is", "what are",
        "when is", "when does", "how much", "how many", "latest", "news",
        "どこ", "どうやって", "レシピ", "作り方", "どんな", "とは", "いくら", "最新",
    ]

    func detect(in userMessage: String) -> LookupIntent {
        let lowercasedMessage = userMessage.lowercased()
        if Self.explicitLookupPhrases.contains(where: { lowercasedMessage.contains($0) }) {
            return .explicitLookup
        }
        if Self.suggestsLookupPhrases.contains(where: { lowercasedMessage.contains($0) }) {
            return .suggestsLookup
        }
        return .none
    }
}
