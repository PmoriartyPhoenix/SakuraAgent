import Testing
import Foundation
@testable import SakuraAgent

@MainActor
struct DocumentPassageCacheTests {
    private func makeTempFile(contents: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("a.txt")
        try contents.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// Background embeds run in a detached `Task`; this polls
    /// `inProgressFileCount` rather than sleeping a fixed amount, so the
    /// test is fast when the task finishes quickly and still passes if
    /// it's briefly slower.
    private func waitUntilIdle(_ cache: DocumentPassageCache, timeout: TimeInterval = 60) async {
        let deadline = Date().addingTimeInterval(timeout)
        while cache.inProgressFileCount > 0, Date() < deadline {
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test func completeEntryIsReturnedAsIsWithNoBackgroundTask() throws {
        let fileURL = try makeTempFile(contents: "hello world")
        let cache = DocumentPassageCache()
        let passage = DocumentPassage(text: "hello world", embedding: [])

        cache.store(passages: [passage], isComplete: true, for: fileURL, language: .english, embeddingBackend: nil)

        #expect(cache.inProgressFileCount == 0)
        #expect(cache.cachedPassages(for: fileURL, language: .english)?.passages == [passage])
        #expect(cache.cachedPassages(for: fileURL, language: .english)?.isComplete == true)
    }

    @Test func incompleteEntryStartsExactlyOneBackgroundTask() throws {
        let fileURL = try makeTempFile(contents: "hello world")
        let cache = DocumentPassageCache()
        let passage = DocumentPassage(text: "hello", embedding: [])

        cache.store(passages: [passage], isComplete: false, for: fileURL, language: .english, embeddingBackend: nil)
        // No `await` between `store` and this check — the main actor can't
        // have context-switched to run the background task's completion
        // handler yet, so this is deterministic, not a race.
        #expect(cache.inProgressFileCount == 1)
    }

    @Test func backgroundEmbedCompletesAndMarksTheEntryComplete() async throws {
        let fileURL = try makeTempFile(contents: "hello world, this is the full file contents.")
        let cache = DocumentPassageCache()

        cache.store(passages: [DocumentPassage(text: "hello", embedding: [])], isComplete: false, for: fileURL, language: .english, embeddingBackend: nil)
        await waitUntilIdle(cache)

        let result = cache.cachedPassages(for: fileURL, language: .english)
        #expect(result?.isComplete == true)
        #expect(cache.inProgressFileCount == 0)
    }

    @Test func concurrentRequestsForTheSameFileShareOneTask() throws {
        let fileURL = try makeTempFile(contents: "hello world")
        let cache = DocumentPassageCache()

        cache.store(passages: [DocumentPassage(text: "hello", embedding: [])], isComplete: false, for: fileURL, language: .english, embeddingBackend: nil)
        cache.store(passages: [DocumentPassage(text: "hello again", embedding: [])], isComplete: false, for: fileURL, language: .english, embeddingBackend: nil)

        #expect(cache.inProgressFileCount == 1)
    }

    @Test func aChangedModificationDateInvalidatesTheEntry() throws {
        let fileURL = try makeTempFile(contents: "hello world")
        let cache = DocumentPassageCache()
        let passage = DocumentPassage(text: "hello world", embedding: [])
        cache.store(passages: [passage], isComplete: true, for: fileURL, language: .english, embeddingBackend: nil)
        #expect(cache.cachedPassages(for: fileURL, language: .english) != nil)

        // Sleep briefly so the new modification date is guaranteed to
        // differ from the first write's, then rewrite the file in place.
        Thread.sleep(forTimeInterval: 1.1)
        try "hello world, now edited".write(to: fileURL, atomically: true, encoding: .utf8)

        #expect(cache.cachedPassages(for: fileURL, language: .english) == nil)
    }

    @Test func leastRecentlyUsedEntryIsEvictedAtTheMemoryCap() throws {
        let fileA = try makeTempFile(contents: "file a")
        let fileB = try makeTempFile(contents: "file b")
        let fileC = try makeTempFile(contents: "file c")
        // Each stored passage's text is ~100 bytes; a cap of 250 fits two
        // entries but not three.
        let cache = DocumentPassageCache(memoryCapBytes: 250)
        let bigText = String(repeating: "x", count: 100)

        cache.store(passages: [DocumentPassage(text: bigText, embedding: [])], isComplete: true, for: fileA, language: .english, embeddingBackend: nil)
        cache.store(passages: [DocumentPassage(text: bigText, embedding: [])], isComplete: true, for: fileB, language: .english, embeddingBackend: nil)
        // Touch `fileB` so it's more recently used than `fileA`.
        _ = cache.cachedPassages(for: fileB, language: .english)
        cache.store(passages: [DocumentPassage(text: bigText, embedding: [])], isComplete: true, for: fileC, language: .english, embeddingBackend: nil)

        #expect(cache.cachedPassages(for: fileA, language: .english) == nil)
        #expect(cache.cachedPassages(for: fileB, language: .english) != nil)
        #expect(cache.cachedPassages(for: fileC, language: .english) != nil)
    }

    @Test func invalidatingAFolderCancelsItsInFlightTaskAndDropsItsEntries() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fileURL = directory.appendingPathComponent("a.txt")
        try "hello world".write(to: fileURL, atomically: true, encoding: .utf8)
        let cache = DocumentPassageCache()
        cache.store(passages: [DocumentPassage(text: "hello", embedding: [])], isComplete: false, for: fileURL, language: .english, embeddingBackend: nil)
        #expect(cache.inProgressFileCount == 1)

        cache.invalidate(underFolder: directory)

        #expect(cache.inProgressFileCount == 0)
        #expect(cache.cachedPassages(for: fileURL, language: .english) == nil)
    }

    @Test func aFileOverTheInlineCapIsSearchedWholeOnTheSecondQuery() async throws {
        let filler = String(repeating: "filler word. ", count: 10)
        let content = "\(filler) MARKERPHRASE appears only near the end of this document."
        #expect(content.utf8.count > 60) // sanity: longer than the inline cap below
        let fileURL = try makeTempFile(contents: content)
        let cache = DocumentPassageCache()
        let ranker = DocumentPassageRanker(timeBudget: 60, inlineCapCharacters: 60, embeddingBackendProvider: { _ in nil })
        let hit = DocumentHit(fileURL: fileURL, title: "a.txt", snippet: "", modified: nil, relevance: 0.5)

        let firstRound = await ranker.rank(query: "MARKERPHRASE", candidates: [hit], language: .english, cache: cache)
        let firstFoundIt = firstRound.contains { $0.bestPassages.contains { $0.contains("MARKERPHRASE") } }
        #expect(!firstFoundIt)

        await waitUntilIdle(cache)

        let secondRound = await ranker.rank(query: "MARKERPHRASE", candidates: [hit], language: .english, cache: cache)
        let secondFoundIt = secondRound.contains { $0.bestPassages.contains { $0.contains("MARKERPHRASE") } }
        #expect(secondFoundIt)
    }
}
