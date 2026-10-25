import Foundation

/// What typing a trigger phrase means to act on.
nonisolated enum ChatTriggerMatch: Equatable {
    /// The whole draft was just the phrase — act on the assistant's last
    /// reply (shown in `TranslatedResponsePopupView`, display-only; see
    /// that view's header for why a transcript edit isn't an option here).
    case lastResponse(ChatTrigger)
    /// The draft was `phrase: text` — act on `text` only, replacing the
    /// draft with the result (same "suggest, never auto-send" convention
    /// `MathNotationConverter`'s banner already uses).
    case specificText(ChatTrigger, text: String)
}

/// Pure phrase matching — literal strings, not patterns, since every
/// trigger (built-in or custom) is just a fixed list of phrases a person
/// chose to type, unlike `MathNotationDetector`'s regexes over open-ended
/// math phrasing.
nonisolated enum ChatTriggerDetector {
    private static let separators: [Character] = [":", "："]

    static func match(_ draftText: String, triggers: [ChatTrigger]) -> ChatTriggerMatch? {
        let trimmed = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lowered = trimmed.lowercased()

        for trigger in triggers {
            for phrase in trigger.phrases {
                let loweredPhrase = phrase.lowercased()
                guard !loweredPhrase.isEmpty else { continue }
                if lowered == loweredPhrase {
                    return .lastResponse(trigger)
                }
                for separator in separators {
                    let prefix = "\(loweredPhrase)\(separator)"
                    guard lowered.hasPrefix(prefix) else { continue }
                    let text = String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                    guard !text.isEmpty else { continue }
                    return .specificText(trigger, text: text)
                }
            }
        }
        return nil
    }
}
