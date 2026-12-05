import Testing
import Foundation
@testable import SakuraAgent

@MainActor
struct DocumentPassageRankerTests {
    private func makeTempFile(named name: String, contents: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(name)
        try contents.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private func makeHit(for url: URL) -> DocumentHit {
        DocumentHit(fileURL: url, title: url.lastPathComponent, snippet: "", modified: nil, relevance: 0.5)
    }

    @Test func semanticallyCloserPassageOutranksAnExactButUnrelatedMatch() async throws {
        let lexicalOnlyFile = try makeTempFile(
            named: "lexical.txt",
            contents: "QUERYTOKEN appears right here, but this passage is otherwise UNRELATED_MARKER content."
        )
        let semanticFile = try makeTempFile(
            named: "semantic.txt",
            contents: "This passage never spells out the search term, but it is RELATED_MARKER in meaning."
        )

        let fakeBackend = FakeEmbeddingBackend { text in
            if text.contains("UNRELATED_MARKER") { return [-1, 0] }
            if text.contains("RELATED_MARKER") { return [0.99, 0.01] }
            if text.contains("QUERYTOKEN") { return [1, 0] }
            return [0, 0]
        }
        let ranker = DocumentPassageRanker(embeddingBackendProvider: { _ in fakeBackend })

        let ranked = await ranker.rank(
            query: "QUERYTOKEN",
            candidates: [makeHit(for: lexicalOnlyFile), makeHit(for: semanticFile)],
            language: .english,
            cache: DocumentPassageCache()
        )

        #expect(ranked.first?.hit.fileURL == semanticFile)
    }

    @Test func aNilEmbedderFallsBackToLexicalScoring() async throws {
        let matchingFile = try makeTempFile(named: "matching.txt", contents: "The quick brown fox jumps over the lazy dog.")
        let nonMatchingFile = try makeTempFile(named: "nonmatching.txt", contents: "Completely different subject matter entirely.")

        // A generous time budget so a slow, shared CI runner cannot cut ranking short.
        let ranker = DocumentPassageRanker(timeBudget: 60, embeddingBackendProvider: { _ in nil })

        let ranked = await ranker.rank(
            query: "quick fox",
            candidates: [makeHit(for: nonMatchingFile), makeHit(for: matchingFile)],
            language: .english,
            cache: DocumentPassageCache()
        )

        #expect(ranked.first?.hit.fileURL == matchingFile)
    }

    @Test func aZeroTimeBudgetReturnsPromptlyWithoutHanging() async throws {
        let file = try makeTempFile(named: "a.txt", contents: "Some content to search through.")
        let ranker = DocumentPassageRanker(timeBudget: 0, embeddingBackendProvider: { _ in nil })

        let ranked = await ranker.rank(query: "content", candidates: [makeHit(for: file)], language: .english, cache: DocumentPassageCache())

        #expect(ranked.count <= 1)
    }
}
