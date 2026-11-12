import Foundation
import ManifoldKit

/// Replaces ManifoldKit's built-in `WebSearchToolSource` with a
/// `search_web` tool that also accepts an optional `category`, so the
/// model can pick a category itself rather than always getting
/// whatever's hinted in Settings — see `CategoryResolutionPolicy` for how
/// a request, the hint, and the block list combine. When the resolved
/// categories overlap `SearchCategoryCatalog.japanSearchTriggerCategories`
/// (and Japan Search is enabled in Settings), also queries Japan Search
/// and merges its results in alongside SearXNG's, through
/// `SearxngWebSearchRuntime.search(query:categories:supplementalResults:)`.
///
/// When `siteRestriction` is set (Website Helper → `AssistantMode.
/// webSearchSiteRestriction`, currently "wix.com"), every SearXNG query is
/// scoped to just that domain — the mode is about one specific website
/// builder, so a lookup should only ever search that system's own
/// documentation, never the open web.
@MainActor
final class CategorizedWebSearchToolSource: SessionToolSource {
    /// `SearxngWebSearchRuntime` is `Sendable` (`WebSearchRuntime: AnyObject,
    /// Sendable`), so this `let` is already readable from the `nonisolated`
    /// `resolve` below with no extra annotation — the actor-hop still
    /// happens normally on the `await runtime.search(...)` call itself,
    /// same as `WebSearchCoordinator` being referenced from a `nonisolated`
    /// tool's `resolve`.
    private let runtime: SearxngWebSearchRuntime
    private let webSearchSettings: WebSearchSettingsStore
    private let japanSearchClient: any RawWebSearchClient
    private let policy: CategoryResolutionPolicy
    private let siteRestriction: String?

    init(
        runtime: SearxngWebSearchRuntime,
        webSearchSettings: WebSearchSettingsStore,
        siteRestriction: String? = nil,
        japanSearchClient: any RawWebSearchClient = JapanSearchClient(),
        policy: CategoryResolutionPolicy = CategoryResolutionPolicy()
    ) {
        self.runtime = runtime
        self.webSearchSettings = webSearchSettings
        self.siteRestriction = siteRestriction
        self.japanSearchClient = japanSearchClient
        self.policy = policy
    }

    /// Appends a `site:` operator to scope the query to `siteRestriction`
    /// — SearXNG passes `q` straight through to its backing engines, and
    /// `site:` is standard search syntax every mainstream engine (Google,
    /// Bing, DuckDuckGo, Brave, Startpage) already honors, so this needs
    /// no SearXNG-specific parameter. Pulled out as a pure function so the
    /// scoping logic is unit-testable without a `ChatSession`.
    nonisolated static func effectiveQuery(for query: String, siteRestriction: String?) -> String {
        guard let siteRestriction, !siteRestriction.isEmpty else { return query }
        return "\(query) site:\(siteRestriction)"
    }

    /// Reduces a model-supplied `site` argument to a bare domain, whether
    /// it pasted a full URL (as a user would, e.g. "https://support.wix.
    /// com/en/") or already just the host. `nil` for blank input.
    nonisolated static func normalizeSite(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let url = URL(string: trimmed), let host = url.host {
            return host
        }
        return trimmed
    }

    nonisolated func toolDefinitions(for session: ChatSession) async -> [ToolDefinition] {
        let restrictionNote = siteRestriction.map {
            """
             This mode defaults to restricting results to \($0). If the user is working with a \
            different system and you don't already know its documentation site, ask them to paste its \
            base URL rather than guessing or searching the open web — then pass it as "site".
            """
        } ?? ""
        return [
            ToolDefinition(
                name: "search_web",
                description: """
                Search the web for current information. Use for recent events, news, prices, or facts \
                that may have changed. Optionally set "category" to focus the search. For questions \
                about Japanese cultural heritage, history, art, or books, pick whichever of "images", \
                "videos", "music", "files", or "map" best fits — this also searches Japan's national \
                library/museum/archive database (Japan Search) alongside the ordinary web.\(restrictionNote)
                """,
                parameters: .object([
                    "type": .string("object"),
                    "properties": .object([
                        "query": .object([
                            "type": .string("string"),
                            "description": .string("The search query")
                        ]),
                        "category": .object([
                            "type": .string("string"),
                            "enum": .array(SearchCategoryCatalog.categories.map { .string($0.id) }),
                            "description": .string("Optional. Focuses the search on a specific category instead of the default.")
                        ]),
                        "site": .object([
                            "type": .string("string"),
                            "description": .string("Optional. Restricts the search to this domain (e.g. \"wix.com\"), overriding this mode's default.")
                        ])
                    ]),
                    "required": .array([.string("query")])
                ])
            )
        ]
    }

    nonisolated func resolve(
        toolName: String,
        arguments: String,
        session: ChatSession
    ) async throws -> ToolResult {
        guard toolName == "search_web" else {
            return ToolResult(callId: toolName, content: "Unknown tool: \(toolName)", errorKind: .unknownTool)
        }
        guard
            let data = arguments.data(using: .utf8),
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let query = json["query"] as? String,
            !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            return ToolResult(callId: toolName, content: "Invalid arguments", errorKind: .invalidArguments)
        }
        let requestedCategory = json["category"] as? String
        // The model's own `site` wins outright over this mode's default —
        // same "explicit request beats the default" precedence as
        // `category`. Once it learns the base URL (by asking the user, if
        // it didn't already know one), it should keep passing it on every
        // subsequent call in this conversation.
        let effectiveSiteRestriction = (json["site"] as? String).flatMap(Self.normalizeSite) ?? siteRestriction

        let resolved = policy.resolve(
            requestedCategory: requestedCategory,
            hinted: webSearchSettings.hintedCategories,
            blocked: webSearchSettings.blockedCategories
        )
        // A site-restricted mode (Website Helper) means "only that
        // system's own documentation" — Japan Search is a different
        // source entirely, so it's suppressed outright rather than mixing
        // in unrelated results.
        let shouldQueryJapanSearch = effectiveSiteRestriction == nil
            && webSearchSettings.isJapanSearchEnabled
            && !resolved.isDisjoint(with: SearchCategoryCatalog.japanSearchTriggerCategories)

        do {
            var supplementalResults: [SearchResult] = []
            if shouldQueryJapanSearch {
                supplementalResults = (try? await japanSearchClient.search(query: query, maxResults: 5, categories: [])) ?? []
            }
            let scopedQuery = Self.effectiveQuery(for: query, siteRestriction: effectiveSiteRestriction)
            let content = try await runtime.search(query: scopedQuery, categories: resolved, supplementalResults: supplementalResults)
            return ToolResult(callId: toolName, content: content)
        } catch {
            return ToolResult(callId: toolName, content: "Search failed: \(error.localizedDescription)", errorKind: .transient)
        }
    }
}
