import Foundation

/// Recognizes a greeting ("hi, my name is Emi, what is yours?") and builds
/// the instruction that makes the model greet back as Sakura Agent and then
/// explain what it can answer. Not a `ChatTrigger`: those match a fixed
/// phrase or `phrase: text`, while a greeting is free-form, so this matches
/// on how the message starts and how short it is.
nonisolated enum GreetingDetector {
    private static let greetingStarts = [
        "hi", "hello", "hey", "howdy", "yo", "greetings",
        "good morning", "good afternoon", "good evening",
        "こんにちは", "こんばんは", "おはよう", "はじめまして", "やあ",
        "konnichiwa", "konbanwa", "ohayo", "hajimemashite",
    ]

    /// A longer message is a real question that merely opens with "hi".
    private static let maxWords = 12

    static func isGreeting(_ draft: String) -> Bool {
        let lowered = draft.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lowered.isEmpty, !lowered.contains(where: \.isNumber) else { return false }
        guard lowered.split(whereSeparator: { $0.isWhitespace }).count <= maxWords else { return false }
        return greetingStarts.contains { start in
            guard lowered.hasPrefix(start) else { return false }
            // "hi" must not match "history" — the next character has to end the word.
            let rest = lowered.dropFirst(start.count)
            guard let next = rest.first else { return true }
            return !next.isLetter || start.unicodeScalars.contains { $0.value > 0x2FFF }
        }
    }

    /// Appended to the user's message for this one turn, like
    /// `TriggerDirective.userPromptSuffix`; `nil` when it isn't a greeting.
    static func userPromptSuffix(for draft: String) -> String? {
        guard isGreeting(draft) else { return nil }
        return """
            [Greeting detected. Greet the user back in the same style, using their name if they gave one \
            (for example "Hi Emi, I am Sakura Agent."), and say your name is Sakura Agent. If they asked \
            for your name, that answers it. Then briefly explain what you can answer in the current mode, \
            for example: step-by-step homework and math help, Japanese and English translation and kanji \
            lookup, dictionary lookups, web search, and checking that the models and connections are \
            working (say "status check"). Keep it short and friendly, and invite them to ask something.]
            """
    }
}
