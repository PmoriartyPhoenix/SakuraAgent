import Foundation
import ManifoldKit

/// A `SessionToolSource` that advertises a `search_documents` tool, parallel
/// to `WebSearchToolSource`/`ImageSearchToolSource` but over the folders the
/// user chose in this window's Folders tab (`DocumentSearchScope`). Runs
/// Spotlight, then `DocumentPassageRanker`'s semantic re-rank, then hands
/// the hits to `VisualSearchStore` the same way web search results are
/// captured.
@MainActor
final class DocumentSearchToolSource: SessionToolSource {
    private let client: any DocumentSearchClient
    private let ranker: DocumentPassageRanker
    private let scope: DocumentSearchScope
    private let visualSearchStore: VisualSearchStore
    private let ownerID: UUID
    private let language: @MainActor () -> SupportedLanguage

    init(
        client: any DocumentSearchClient = SpotlightDocumentSearchClient(),
        ranker: DocumentPassageRanker = DocumentPassageRanker(),
        scope: DocumentSearchScope,
        visualSearchStore: VisualSearchStore,
        ownerID: UUID,
        language: @escaping @MainActor () -> SupportedLanguage
    ) {
        self.client = client
        self.ranker = ranker
        self.scope = scope
        self.visualSearchStore = visualSearchStore
        self.ownerID = ownerID
        self.language = language
    }

    nonisolated func toolDefinitions(for session: ChatSession) async -> [ToolDefinition] {
        [
            ToolDefinition(
                name: "search_documents",
                description: """
                Search the user's own documents, in folders they've chosen ahead of time, for a query. \
                Use this when the user asks about their own files or notes rather than the public web.
                """,
                parameters: .object([
                    "type": .string("object"),
                    "properties": .object([
                        "query": .object([
                            "type": .string("string"),
                            "description": .string("The document search query")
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
        guard toolName == "search_documents" else {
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

        let (folders, cache, activeLanguage) = await MainActor.run { (scope.folders, scope.cache, language()) }
        guard !folders.isEmpty else {
            return ToolResult(callId: toolName, content: "No document folders are configured for this chat window.")
        }

        do {
            let spotlightHits = try await client.search(query: query, in: folders, maxResults: 15)
            guard !spotlightHits.isEmpty else {
                return ToolResult(callId: toolName, content: DocumentSearchFormatter.noResultsMessage(language: activeLanguage))
            }

            let ranked = await ranker.rank(query: query, candidates: spotlightHits, language: activeLanguage, cache: cache)
            guard !ranked.isEmpty else {
                return ToolResult(callId: toolName, content: DocumentSearchFormatter.noResultsMessage(language: activeLanguage))
            }

            let finalHits = ranked.map { ranked in
                DocumentHit(
                    fileURL: ranked.hit.fileURL,
                    title: ranked.hit.title,
                    snippet: ranked.bestPassages.first ?? ranked.hit.snippet,
                    modified: ranked.hit.modified,
                    relevance: ranked.relevance
                )
            }
            await MainActor.run {
                visualSearchStore.capture(documentHits: finalHits, query: query, ownerID: ownerID)
            }
            return ToolResult(
                callId: toolName,
                content: DocumentSearchFormatter.formatForModel(finalHits, language: activeLanguage)
            )
        } catch {
            return ToolResult(callId: toolName, content: "Document search failed: \(error.localizedDescription)", errorKind: .transient)
        }
    }
}
