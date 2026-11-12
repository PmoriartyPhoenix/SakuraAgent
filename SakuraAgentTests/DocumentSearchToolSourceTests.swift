import Testing
import Foundation
import ManifoldKit
@testable import SakuraAgent

@MainActor
struct DocumentSearchToolSourceTests {
    private func makeTempFile(contents: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("notes.txt")
        try contents.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private func makeSource(
        client: FakeDocumentSearchClient.Behavior = .reply([]),
        scope: DocumentSearchScope,
        store: VisualSearchStore,
        ownerID: UUID
    ) -> DocumentSearchToolSource {
        DocumentSearchToolSource(
            client: FakeDocumentSearchClient(behavior: client),
            ranker: DocumentPassageRanker(embeddingBackendProvider: { _ in nil }),
            scope: scope,
            visualSearchStore: store,
            ownerID: ownerID,
            language: { .english }
        )
    }

    @Test func unknownToolNameIsRejected() async throws {
        let source = makeSource(scope: DocumentSearchScope(), store: VisualSearchStore(), ownerID: UUID())
        let result = try await source.resolve(toolName: "not_search_documents", arguments: "{}", session: ChatSession())
        #expect(result.errorKind == .unknownTool)
    }

    @Test func missingQueryIsInvalidArguments() async throws {
        let source = makeSource(scope: DocumentSearchScope(), store: VisualSearchStore(), ownerID: UUID())
        let result = try await source.resolve(toolName: "search_documents", arguments: "{}", session: ChatSession())
        #expect(result.errorKind == .invalidArguments)
    }

    @Test func noFoldersConfiguredReturnsAMessageWithoutCallingTheClient() async throws {
        // `.fail` would surface as a "Document search failed" error-kind
        // result if the client were ever actually called — since it
        // isn't, this should hit the "no folders" branch instead.
        let source = makeSource(client: .fail, scope: DocumentSearchScope(), store: VisualSearchStore(), ownerID: UUID())
        let result = try await source.resolve(toolName: "search_documents", arguments: #"{"query": "budget"}"#, session: ChatSession())
        #expect(result.errorKind == nil)
        #expect(result.content.contains("No document folders"))
    }

    @Test func noMatchingHitsReturnsTheNoResultsMessage() async throws {
        let scope = DocumentSearchScope()
        scope.addFolders([FileManager.default.temporaryDirectory])
        let source = makeSource(client: .reply([]), scope: scope, store: VisualSearchStore(), ownerID: UUID())

        let result = try await source.resolve(toolName: "search_documents", arguments: #"{"query": "budget"}"#, session: ChatSession())

        #expect(result.errorKind == nil)
        #expect(result.content.contains(DocumentSearchFormatter.noResultsMessage(language: .english)))
    }

    @Test func aFailedSpotlightCallReturnsATransientError() async throws {
        let scope = DocumentSearchScope()
        scope.addFolders([FileManager.default.temporaryDirectory])
        let source = makeSource(client: .fail, scope: scope, store: VisualSearchStore(), ownerID: UUID())

        let result = try await source.resolve(toolName: "search_documents", arguments: #"{"query": "budget"}"#, session: ChatSession())

        #expect(result.errorKind == .transient)
    }

    @Test func successfulSearchFormatsResultsAndCapturesIntoTheStore() async throws {
        let fileURL = try makeTempFile(contents: "Our budget for next quarter is finalized.")
        let scope = DocumentSearchScope()
        scope.addFolders([fileURL.deletingLastPathComponent()])
        let store = VisualSearchStore()
        let ownerID = UUID()
        store.beginRound(ownerID: ownerID)
        let hit = DocumentHit(fileURL: fileURL, title: "notes.txt", snippet: "Our budget for next quarter", modified: nil, relevance: 0.6)
        let source = makeSource(client: .reply([hit]), scope: scope, store: store, ownerID: ownerID)

        let result = try await source.resolve(toolName: "search_documents", arguments: #"{"query": "budget"}"#, session: ChatSession())

        #expect(result.errorKind == nil)
        #expect(result.content.contains("notes.txt"))
        #expect(result.content.contains(fileURL.path))

        let captured = store.pendingRoundSnapshot()
        #expect(captured.items.contains { $0.title == "notes.txt" })
    }
}
