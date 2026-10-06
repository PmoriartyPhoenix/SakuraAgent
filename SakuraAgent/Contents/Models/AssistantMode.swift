import Foundation

/// Identifiers for tools a mode may call once tool-calling exists (Phase 6's
/// web search, this phase's page opener). Inert until then — the model
/// isn't wired to any tool-calling runtime yet, same "ready but not yet
/// called" pattern as Phase 2/3.
nonisolated enum AssistantToolIdentifier: String, Equatable, Sendable {
    case openWebPage
    case searchWeb
}

/// Which kind of question or task session this is. Selects the system
/// prompt, default model, and allowed tools (plan: "AssistantMode model").
/// Extensible: add a case here, plus a branch in each computed property
/// below, when a new mode is needed.
nonisolated enum AssistantMode: String, CaseIterable, Identifiable, Equatable, Sendable {
    case websiteHelper
    case homeworkHelper
    case generalHelper

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .websiteHelper: return String(localized: "Website Helper")
        case .homeworkHelper: return String(localized: "Homework Helper")
        case .generalHelper: return String(localized: "General Helper")
        }
    }

    /// The model to use unless the router (Phase 2) or a manual override
    /// picks a different one.
    var defaultModelName: String {
        "qwen3:8b"
    }

    var allowedTools: [AssistantToolIdentifier] {
        switch self {
        case .websiteHelper: return [.openWebPage]
        case .generalHelper: return [.openWebPage, .searchWeb]
        case .homeworkHelper: return []
        }
    }

    /// Whether web search defaults to on for this mode (plan: "General
    /// Helper web search is on by default"). Phase 6 wires the actual
    /// search; this is just the setting each mode starts with.
    var isWebSearchEnabledByDefault: Bool {
        self == .generalHelper
    }

    /// The system prompt for this mode, in the given language.
    ///
    /// Website Helper and General Helper delegate to their own session
    /// types (`WixGuidanceSession`, `GeneralHelperSession`) so prompt
    /// wording lives next to the feature it belongs to. Homework Helper's
    /// full Socratic/guardrailed prompt is Phase 7 scope
    /// (`HomeworkHelperSession`, per the plan); this is a minimal interim
    /// prompt so the mode is still usable end to end before Phase 7 lands.
    func systemPrompt(language: SupportedLanguage) -> String {
        switch self {
        case .websiteHelper:
            return WixGuidanceSession.systemPrompt(language: language, activeStep: nil)
        case .generalHelper:
            return GeneralHelperSession.systemPrompt(language: language)
        case .homeworkHelper:
            return Self.interimHomeworkHelperSystemPrompt(language: language)
        }
    }

    private static func interimHomeworkHelperSystemPrompt(language: SupportedLanguage) -> String {
        switch language {
        case .english:
            return """
            You help a student work toward the answer herself. Ask what she's \
            already tried, explain the method rather than the result, and never \
            state the final answer.
            """
        case .japanese:
            return """
            生徒が自分で答えにたどり着けるように手伝ってください。すでに試したことを尋ね、\
            結果ではなく方法を説明し、最終的な答えは決して言わないでください。
            """
        }
    }
}
