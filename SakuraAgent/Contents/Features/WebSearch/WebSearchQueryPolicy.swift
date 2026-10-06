import Foundation

/// Builds the actual query sent to the search provider, applying each
/// mode's bias, and decides whether search is allowed at all right now.
/// Deliberately takes only the raw question text (plus, for General
/// Helper, an optional macOS version) as input — there is no parameter for
/// plan text, names, or chat history, so it's structurally impossible for
/// this type to leak them into a query (plan: "build queries from the
/// question only (never the uploaded plan text, names, or chat history)").
nonisolated struct WebSearchQueryPolicy {
    /// - Website Helper: bias toward official Wix help content (plan:
    ///   "bias queries toward official Wix help content").
    /// - General Helper: the macOS major version may be appended as the
    ///   only extra context (plan: "no other personal data").
    /// - Homework Helper: rewritten to ask how to solve or explain, not to
    ///   look up the literal problem (plan: "rewrite the query... not to
    ///   look up the literal problem"). This is a heuristic prefix, not a
    ///   model-driven rewrite — a real paraphrase needs an LLM call, which
    ///   doesn't exist at this layer; see `Docs/Decisions/Phase6-Web-Search.md`.
    static func buildQuery(for mode: AssistantMode, rawQuestion: String, macOSMajorVersion: Int? = nil, language: SupportedLanguage) -> String {
        let trimmed = rawQuestion.trimmingCharacters(in: .whitespacesAndNewlines)
        switch mode {
        case .websiteHelper:
            return "\(trimmed) Wix"
        case .generalHelper:
            guard let macOSMajorVersion else { return trimmed }
            return "\(trimmed) macOS \(macOSMajorVersion)"
        case .homeworkHelper:
            switch language {
            case .english: return "how to solve or explain: \(trimmed)"
            case .japanese: return "解き方や説明の方法: \(trimmed)"
            }
        }
    }

    /// Whether search is allowed for `mode` right now, combining the
    /// per-mode default/override (`WebSearchSettingsStore`) — Homework
    /// Helper has no additional gate here beyond that store, since the
    /// "parent setting" the plan mentions is exactly what the store's
    /// per-mode toggle is.
    static func isSearchAllowed(for mode: AssistantMode, settings: WebSearchSettingsStore) -> Bool {
        settings.isEnabled(for: mode)
    }
}
