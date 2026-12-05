import Foundation
import ManifoldKit

/// Gives the model a `set_app_language` tool: when the user asks for something in Japanese or
/// English (for example "give me the instructions in Japanese", or "日本語で説明して"), the model
/// switches the whole app to that language — replies, prompts and the visible interface — the same
/// as picking it in the toolbar. The choice is pinned until the user writes in a different language.
@MainActor
final class LanguageToolSource: SessionToolSource {
    // `nonisolated`: a plain constant, read by the nonisolated tool-definition and resolve code.
    nonisolated static let toolName = "set_app_language"

    private let controller: LanguagePreferenceController

    init(controller: LanguagePreferenceController) {
        self.controller = controller
    }

    nonisolated func toolDefinitions(for session: ChatSession) async -> [ToolDefinition] {
        [
            ToolDefinition(
                name: Self.toolName,
                description: """
                Switch the whole app (your replies and the visible interface) to Japanese or English. \
                Call this first when the user asks for an answer, explanation or instructions in one of \
                those languages, or asks to change the app's language. Do not call it just because the \
                user wrote in that language; the app follows that automatically.
                """,
                parameters: .object([
                    "type": .string("object"),
                    "properties": .object([
                        "language": .object([
                            "type": .string("string"),
                            "enum": .array([.string("japanese"), .string("english")]),
                            "description": .string("The language to switch the app to.")
                        ])
                    ]),
                    "required": .array([.string("language")])
                ])
            )
        ]
    }

    nonisolated func resolve(toolName: String, arguments: String, session: ChatSession) async throws -> ToolResult {
        guard toolName == Self.toolName else {
            return ToolResult(callId: toolName, content: "Unknown tool: \(toolName)", errorKind: .unknownTool)
        }
        guard
            let data = arguments.data(using: .utf8),
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let requested = json["language"] as? String,
            let language = Self.language(named: requested)
        else {
            return ToolResult(callId: toolName, content: "Invalid arguments: language must be \"japanese\" or \"english\".", errorKind: .invalidArguments)
        }
        return await MainActor.run {
            let alreadySet = controller.languageForModelPrompt == language && controller.preference.resolvedLanguage != nil
            controller.selectManualLanguage(language)
            let name = language == .japanese ? "Japanese" : "English"
            let prefix = alreadySet ? "The app was already set to \(name)." : "The app is now set to \(name)."
            return ToolResult(callId: toolName, content: "\(prefix) Write the rest of this reply in \(name).")
        }
    }

    /// Accepts the language's English name, its code, or its own name for it.
    nonisolated static func language(named name: String) -> SupportedLanguage? {
        switch name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "japanese", "ja", "jp", "nihongo", "日本語", "にほんご":
            return .japanese
        case "english", "en", "eigo", "英語", "えいご":
            return .english
        default:
            return nil
        }
    }
}
