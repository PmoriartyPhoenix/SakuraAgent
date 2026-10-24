import Foundation
import ManifoldKit

/// A `SessionToolSource` that advertises a `search_images` tool to the
/// language model, parallel to ManifoldKit's own `WebSearchToolSource` but
/// for picture results: instead of folding results into the chat transcript
/// as text, it hands them to `RichContentViewerController`, which opens the
/// resizable "search-media" window (`MainChatWindowView` watches
/// `currentItem` and calls `openWindow(id:)`).
///
/// Installed alongside `WebSearchToolSource` wherever `WebSearchQueryPolicy`
/// already allows web search for the active mode — same retrieval-only
/// mandate from `SearchResultSanitizer.systemPromptInstruction` applies,
/// since this is still just a search, not a way to post or transmit
/// anything.
@MainActor
final class ImageSearchToolSource: SessionToolSource {
    private let client: any RawImageSearchClient
    private let richContentViewerController: RichContentViewerController
    private let maxResults: Int

    init(
        client: any RawImageSearchClient,
        richContentViewerController: RichContentViewerController,
        maxResults: Int = 12
    ) {
        self.client = client
        self.richContentViewerController = richContentViewerController
        self.maxResults = maxResults
    }

    nonisolated func toolDefinitions(for session: ChatSession) async -> [ToolDefinition] {
        [
            ToolDefinition(
                name: "search_images",
                description: """
                Search the web for images to show the user (e.g. "show me a picture of the Eiffel \
                Tower"). Results open in a separate window for the user to look at directly — do not \
                try to paste, link, or describe the images yourself beyond a brief acknowledgement.
                """,
                parameters: .object([
                    "type": .string("object"),
                    "properties": .object([
                        "query": .object([
                            "type": .string("string"),
                            "description": .string("The image search query")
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
        guard toolName == "search_images" else {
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
        do {
            let results = try await client.searchImages(query: query, maxResults: maxResults)
            guard !results.isEmpty else {
                return ToolResult(callId: toolName, content: "No images were found for \"\(query)\".")
            }
            await MainActor.run {
                richContentViewerController.present(.images(query: query, results: results))
            }
            return ToolResult(
                callId: toolName,
                content: "Found \(results.count) image(s) for \"\(query)\" and opened them in a separate "
                    + "window for the user. Briefly acknowledge this; do not restate the image URLs."
            )
        } catch {
            return ToolResult(callId: toolName, content: "Image search failed: \(error.localizedDescription)", errorKind: .transient)
        }
    }
}
