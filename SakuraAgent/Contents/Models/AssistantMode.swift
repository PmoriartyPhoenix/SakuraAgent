import Foundation

/// Identifiers for tools a mode may call once tool-calling exists (Phase 6's
/// web search, this phase's page opener). Inert until then — the model
/// isn't wired to any tool-calling runtime yet, same "ready but not yet
/// called" pattern as Phase 2/3.
nonisolated enum AssistantToolIdentifier: String, Equatable, Sendable {
    case openWebPage
    case searchWeb
    /// The page-pointer overlay's `open_safari_page`/`point_at_page_elements`
    /// tools (`PagePointerToolSource`) — Website Helper and General Helper
    /// only, since the overlay needs a concrete task-on-a-web-page context.
    case pointAtPage
    /// `import_attached_document_as_plan` (`PlanDocumentToolSource`) —
    /// Website Helper only, since that's the only mode with a floating
    /// checklist to import a plan into.
    case importPlanDocument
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
        case .websiteHelper: return [.openWebPage, .pointAtPage, .importPlanDocument]
        case .generalHelper: return [.openWebPage, .searchWeb, .pointAtPage]
        case .homeworkHelper: return []
        }
    }

    /// Whether web search defaults to on for this mode (plan: "General
    /// Helper web search is on by default"). Phase 6 wires the actual
    /// search; this is just the setting each mode starts with.
    var isWebSearchEnabledByDefault: Bool {
        self == .generalHelper
    }

    /// The system prompt for this mode, in the given language. Each mode
    /// delegates to its own session type (`WixGuidanceSession`,
    /// `GeneralHelperSession`, `HomeworkHelperSession`) so prompt wording
    /// lives next to the feature it belongs to. `includeWebSearchGuidance`
    /// threads through to each session's own Phase 6 parameter — Phase 8
    /// is the first caller that actually has a `WebSearchSettingsStore` to
    /// decide this from.
    func systemPrompt(
        language: SupportedLanguage,
        activePlanStep: WebsitePlanStep? = nil,
        includeWebSearchGuidance: Bool = false,
        kanjiGradeLevel: KanjiGradeLevel = .juniorHighAndAbove
    ) -> String {
        switch self {
        case .websiteHelper:
            return WixGuidanceSession.systemPrompt(language: language, activeStep: activePlanStep, includeWebSearchGuidance: includeWebSearchGuidance, kanjiGradeLevel: kanjiGradeLevel)
        case .generalHelper:
            return GeneralHelperSession.systemPrompt(language: language, includeWebSearchGuidance: includeWebSearchGuidance, kanjiGradeLevel: kanjiGradeLevel)
        case .homeworkHelper:
            return HomeworkHelperSession.systemPrompt(language: language, includeWebSearchGuidance: includeWebSearchGuidance, kanjiGradeLevel: kanjiGradeLevel)
        }
    }
}
