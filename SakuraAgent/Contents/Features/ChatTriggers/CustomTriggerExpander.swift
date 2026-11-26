import Foundation

/// A custom trigger is a shortcut: typing its phrase puts its prompt into the
/// message. Built-in triggers are not expanded — they call tools instead
/// (`DeterministicToolRouter`).
nonisolated enum CustomTriggerExpander {
    /// Where the text typed after the colon goes inside a prompt. Without it
    /// the text is added after the prompt.
    static let textPlaceholder = "{text}"

    /// The message to send in place of `draft`, or `nil` when the draft isn't a
    /// custom trigger. "formal" → the prompt; "formal: some text" → the prompt
    /// with that text worked in.
    static func expansion(for draft: String, triggers: [ChatTrigger]) -> String? {
        guard let match = ChatTriggerDetector.match(draft, triggers: triggers.filter { $0.kind == .custom }) else { return nil }
        switch match {
        case .lastResponse(let trigger):
            return trigger.action.instruction.replacingOccurrences(of: textPlaceholder, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        case .specificText(let trigger, let text):
            let prompt = trigger.action.instruction
            if prompt.contains(textPlaceholder) {
                return prompt.replacingOccurrences(of: textPlaceholder, with: text)
            }
            return "\(prompt)\n\n\(text)"
        }
    }
}
