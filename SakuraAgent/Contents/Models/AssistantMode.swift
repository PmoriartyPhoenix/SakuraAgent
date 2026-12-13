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
    /// `search_documents` (`DocumentSearchToolSource`) — General Helper
    /// only, gated additionally on `DocumentSearchScope.folders` being
    /// non-empty (there's nothing to search until a folder is chosen).
    case searchDocuments
}

/// Which kind of question or task session this is. Selects the system
/// prompt, default model, and allowed tools (plan: "AssistantMode model").
/// Extensible: add a case here, plus a branch in each computed property
/// below, when a new mode is needed.
nonisolated enum AssistantMode: String, CaseIterable, Identifiable, Equatable, Sendable, Codable {
    case websiteHelper
    case homeworkHelper
    case generalHelper

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .websiteHelper: return appString("Website Helper")
        case .homeworkHelper: return appString("Homework Helper")
        case .generalHelper: return appString("General Helper")
        }
    }

    /// A short, user-facing summary of what this mode is for — shown in
    /// the Settings "Modes" section, next to the mode's own tone setting
    /// and "Additional Rules" so each mode's purpose is legible without
    /// having to read its full system prompt.
    var description: String {
        switch self {
        case .websiteHelper:
            return appString("Step-by-step guidance for building or editing a website with the Wix website builder.")
        case .homeworkHelper:
            return appString("Guides toward an answer for homework and schoolwork questions, without just giving the answer away.")
        case .generalHelper:
            return appString("Everyday computer tasks and general questions, with web search when needed.")
        }
    }

    /// A line telling someone how to begin in this mode, shown in an empty chat.
    var howToStart: String {
        switch self {
        case .websiteHelper:
            return appString("To start, upload your website instructions with the [[icon]] Upload Plan button; alternatively, type a brief description of the site you want to build.")
        case .homeworkHelper:
            return appString("To start, type your homework question; you can also scan the page with the [[icon]] Scan Homework button, and you'll be guided step by step.")
        case .generalHelper:
            return appString("To start, type what you need help with, such as a computer task or a general question.")
        }
    }

    /// The toolbar button this mode's start line points at (shown inline where
    /// `[[icon]]` appears in `howToStart`), or `nil` when the mode has none.
    var howToStartButtonSymbol: String? {
        switch self {
        case .websiteHelper: return "list.bullet.clipboard"
        case .homeworkHelper: return "doc.viewfinder"
        case .generalHelper: return nil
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
        case .generalHelper: return [.openWebPage, .searchWeb, .pointAtPage, .searchDocuments]
        case .homeworkHelper: return []
        }
    }

    /// Whether web search defaults to on for this mode (plan: "General
    /// Helper web search is on by default"). Phase 6 wires the actual
    /// search; this is just the setting each mode starts with. Website Helper
    /// is on too: its search is limited to wix.com, and the assistant uses it to
    /// find the editor's login page as the first step of a guide.
    var isWebSearchEnabledByDefault: Bool {
        self == .generalHelper || self == .websiteHelper
    }

    /// When set, `search_web` is scoped to just this domain (via a
    /// `site:` query operator SearXNG passes straight through to its
    /// backing engines) instead of the open web — Website Helper is
    /// helping with the Wix website builder specifically, so a lookup
    /// should only ever search Wix's own documentation, not the general
    /// web. `nil` means unrestricted.
    var webSearchSiteRestriction: String? {
        switch self {
        case .websiteHelper: "wix.com"
        case .generalHelper, .homeworkHelper: nil
        }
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
        kanjiGradeLevel: KanjiGradeLevel = .juniorHighAndAbove,
        mathTarget: MathTarget = .unrestricted,
        websiteHelperLevel: WebsiteHelperLevel = .beginner,
        activePlan: WebsitePlan? = nil
    ) -> String {
        switch self {
        case .websiteHelper:
            return WixGuidanceSession.systemPrompt(language: language, activeStep: activePlanStep, includeWebSearchGuidance: includeWebSearchGuidance, kanjiGradeLevel: kanjiGradeLevel, level: websiteHelperLevel, plan: activePlan)
        case .generalHelper:
            return GeneralHelperSession.systemPrompt(language: language, includeWebSearchGuidance: includeWebSearchGuidance, kanjiGradeLevel: kanjiGradeLevel)
        case .homeworkHelper:
            return HomeworkHelperSession.systemPrompt(language: language, includeWebSearchGuidance: includeWebSearchGuidance, kanjiGradeLevel: kanjiGradeLevel, mathTarget: mathTarget)
        }
    }
}
