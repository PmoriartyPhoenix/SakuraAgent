import Foundation
import Testing
@testable import SakuraAgent

struct SheetMusicFinderTests {
    private struct Down: Error {}

    @Test func resultsAreDeduplicatedRankedAndSourcePagesGiven() async {
        let mutopia = SearchResult(title: "Ode", url: URL(string: "https://www.mutopiaproject.org/ftp/a/a.mid")!, snippet: "<b>public domain</b>")
        let blog = SearchResult(title: "Blog", url: URL(string: "https://blog.example/ode")!, snippet: "")
        let finder = SheetMusicFinder(webSearch: { _, _ in [blog, mutopia] })
        let outcome = await finder.find(SheetMusicSearchRequest(title: "ode", instrument: .piano))
        // The same two results came back for every query but appear once.
        #expect(outcome.results.map(\.url) == [mutopia.url, blog.url])
        #expect(outcome.results.first?.snippet == "public domain")
        #expect(!outcome.webSearchUnavailable)
        #expect(outcome.sourcePages.count == 1)
    }

    @Test func whenEverySearchFailsItIsReportedOfflineButSourcePagesRemain() async {
        let finder = SheetMusicFinder(webSearch: { _, _ in throw Down() })
        let outcome = await finder.find(SheetMusicSearchRequest(title: "ode"))
        #expect(outcome.webSearchUnavailable)
        #expect(outcome.results.isEmpty)
        #expect(!outcome.sourcePages.isEmpty)
    }

    @Test func oneFailedQueryIsNotOffline() async {
        let counter = Counter()
        let finder = SheetMusicFinder(webSearch: { _, _ in
            if await counter.next() == 0 { throw Down() }
            return [SearchResult(title: "x", url: URL(string: "https://a.example/x")!, snippet: "")]
        })
        let outcome = await finder.find(SheetMusicSearchRequest(title: "ode"))
        #expect(!outcome.webSearchUnavailable)
        #expect(outcome.results.count == 1)
    }

    @Test func aBlankTitleIsNeitherSearchedNorOffline() async {
        let finder = SheetMusicFinder(webSearch: { _, _ in throw Down() })
        let outcome = await finder.find(SheetMusicSearchRequest(title: " "))
        #expect(!outcome.webSearchUnavailable)
        #expect(outcome.results.isEmpty)
    }

    // MARK: Saving

    private func temporaryFolder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("SheetMusicTests-\(UUID().uuidString)")
    }

    @Test func savingNeverOverwritesAnExistingFile() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let downloader = SheetMusicDownloader(destinationFolder: folder)
        let url = URL(string: "https://www.mutopiaproject.org/ftp/a/ode.mid")!
        let first = try downloader.save(Data([1]), from: url, kind: .midi)
        let second = try downloader.save(Data([2]), from: url, kind: .midi)
        #expect(first.fileURL.lastPathComponent == "ode.mid")
        #expect(second.fileURL.lastPathComponent == "ode-2.mid")
        #expect(try Data(contentsOf: first.fileURL) == Data([1]))
        #expect(second.kind == .midi)
    }

    @Test func savingAnEmptyFileIsRefused() {
        let downloader = SheetMusicDownloader(destinationFolder: temporaryFolder())
        #expect(throws: SheetMusicDownloadError.refused(.emptyFile)) {
            try downloader.save(Data(), from: URL(string: "https://x.org/a.pdf")!, kind: .pdf)
        }
    }

    @Test func downloadingAnUntrustedLinkIsRefusedBeforeAnyNetworkCall() async {
        let downloader = SheetMusicDownloader(destinationFolder: temporaryFolder())
        await #expect(throws: SheetMusicDownloadError.refused(.notAllowedToDownload)) {
            try await downloader.download(URL(string: "https://random.example/a.pdf")!)
        }
    }
}

private actor Counter {
    private var value = 0
    func next() -> Int { defer { value += 1 }; return value }
}
