import Foundation

/// What the orchestrating model is told when the user's message is a chat
/// trigger: a note for the Thinking block ("Found a trigger — using the X
/// tool") and an instruction appended to the user's message telling it to call the tool.
nonisolated struct TriggerDirective: Equatable, Sendable {
    let trigger: ChatTrigger
    let toolName: String
    /// The text the trigger acts on; `nil` for the whole-phrase form, where the
    /// tool falls back to the assistant's last reply (or needs no text at all).
    let text: String?

    /// Shown in the reply's Thinking block.
    var thinkingNote: EnsembleAgentNote {
        EnsembleAgentNote(
            kind: .status,
            title: "Trigger found",
            text: "Found a trigger: \(trigger.action.summary) — using the \(toolName) tool"
        )
    }

    /// Appended to the user's own message for this one turn, so the model reads
    /// the trigger and the instruction to call its tool together.
    var userPromptSuffix: String {
        var directive = "[Trigger detected: \(trigger.action.summary). Call the `\(toolName)` tool"
        if let text {
            directive += " with the text \"\(text)\""
        } else if trigger.toolTakesText {
            directive += " with no text (it works on your previous reply)"
        } else {
            directive += " (it takes no arguments)"
        }
        directive += ". Don't answer from memory or search the web instead; report the tool's result faithfully and briefly.]"
        return directive
    }
}

/// Recognizes a trigger phrase in the user's message so the orchestrating
/// model can be steered to the matching deterministic tool, rather than being
/// left to guess that "status check" is a command and not a question.
nonisolated enum DeterministicToolRouter {
    static func directive(for draft: String, triggers: [ChatTrigger]) -> TriggerDirective? {
        // Custom triggers are prompt shortcuts (`CustomTriggerExpander`), not tools.
        guard let match = ChatTriggerDetector.match(draft, triggers: triggers.filter { $0.kind != .custom }) else { return nil }
        switch match {
        case .lastResponse(let trigger):
            return TriggerDirective(trigger: trigger, toolName: trigger.toolName, text: nil)
        case .specificText(let trigger, let text):
            return TriggerDirective(trigger: trigger, toolName: trigger.toolName, text: trigger.toolTakesText ? text : nil)
        }
    }
}
