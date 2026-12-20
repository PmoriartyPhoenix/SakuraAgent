import Foundation
import Testing
@testable import SakuraAgent

struct SheetMusicFindTests {
    private func url(_ text: String) -> URL { URL(string: text)! }

    // MARK: File kinds

    @Test func fileKindsComeFromTheExtension() {
        #expect(SheetMusicFileKind.kind(of: url("https://x.org/a.MXL")) == .compressedMusicXML)
        #expect(SheetMusicFileKind.kind(of: url("https://x.org/a.musicxml")) == .musicXML)
        #expect(SheetMusicFileKind.kind(of: url("https://x.org/a.mid")) == .midi)
        #expect(SheetMusicFileKind.kind(of: url("https://x.org/a.pdf")) == .pdf)
        #expect(SheetMusicFileKind.kind(of: url("https://x.org/a.png")) == .image)
        #expect(SheetMusicFileKind.kind(of: url("https://x.org/a.html")) == nil)
        #expect(SheetMusicFileKind.musicXML.isImportedDirectly)
        #expect(!SheetMusicFileKind.pdf.isImportedDirectly)
    }

    // MARK: Classifier

    @Test func aMutopiaFileCanBeDownloaded() {
        let access = SheetMusicResultClassifier.classify(url("https://www.mutopiaproject.org/ftp/BeethovenLv/ode/ode.mid"))
        #expect(access == .download(kind: .midi, source: SheetMusicCatalog.mutopia))
    }

    @Test func aMutopiaPageIsLinkOnly() {
        #expect(SheetMusicResultClassifier.classify(url("https://www.mutopiaproject.org/cgibin/piece-info.cgi?id=528")) == .linkOnly(.notADirectFile))
    }

    @Test func openScoreAndIMSLPAreLinkOnlyEvenForFiles() {
        #expect(SheetMusicResultClassifier.classify(url("https://musescore.com/openscore/a.mxl")) == .linkOnly(.sourceIsLinkOnly))
        #expect(SheetMusicResultClassifier.classify(url("https://imslp.org/images/a.pdf")) == .linkOnly(.sourceIsLinkOnly))
    }

    @Test func storesUnknownSitesAndPlainHTTPAreLinkOnly() {
        #expect(SheetMusicResultClassifier.classify(url("https://www.musicnotes.com/x.pdf")) == .linkOnly(.commercialStore))
        #expect(SheetMusicResultClassifier.classify(url("https://random.example/a.pdf")) == .linkOnly(.unknownSite))
        #expect(SheetMusicResultClassifier.classify(url("http://www.mutopiaproject.org/ftp/a/a.mid")) == .linkOnly(.notHTTPS))
    }

    @Test func aLookAlikeHostIsNotTrusted() {
        #expect(SheetMusicResultClassifier.classify(url("https://mutopiaproject.org.evil.example/ftp/a.mid")) == .linkOnly(.unknownSite))
        #expect(SheetMusicResultClassifier.classify(url("https://evilmutopiaproject.org/ftp/a.mid")) == .linkOnly(.unknownSite))
    }

    @Test func aResultCarriesItsDecisionAndSource() {
        let result = SheetMusicResult(searchResult: SearchResult(
            title: "Ode", url: url("https://www.mutopiaproject.org/ftp/a/a.pdf"), snippet: ""
        ))
        #expect(result.source == SheetMusicCatalog.mutopia)
        #expect(result.host == "www.mutopiaproject.org")
        #expect(result.id == result.url)
    }

    // MARK: Ranker

    @Test func downloadableSourcesRankFirstAndStoresLast() {
        let store = SheetMusicResult(searchResult: SearchResult(title: "Buy Für Elise", url: url("https://www.musicnotes.com/fur"), snippet: "purchase"))
        let unknown = SheetMusicResult(searchResult: SearchResult(title: "Für Elise", url: url("https://blog.example/fur"), snippet: ""))
        let mutopia = SheetMusicResult(searchResult: SearchResult(title: "Für Elise", url: url("https://www.mutopiaproject.org/ftp/a/a.mid"), snippet: "public domain"))
        let imslp = SheetMusicResult(searchResult: SearchResult(title: "Für Elise", url: url("https://imslp.org/wiki/Fur"), snippet: ""))
        let ranked = SheetMusicResultRanker.ranked([store, unknown, imslp, mutopia])
        #expect(ranked.map(\.url) == [mutopia.url, imslp.url, unknown.url, store.url])
    }

    @Test func equalScoresKeepTheirOrder() {
        let first = SheetMusicResult(searchResult: SearchResult(title: "a", url: url("https://a.example/1"), snippet: ""))
        let second = SheetMusicResult(searchResult: SearchResult(title: "b", url: url("https://b.example/2"), snippet: ""))
        #expect(SheetMusicResultRanker.ranked([first, second]).map(\.url) == [first.url, second.url])
    }

    // MARK: Query builder

    @Test func webQueriesAddInstrumentLevelAndEachSource() {
        let request = SheetMusicSearchRequest(title: " Für Elise ", instrument: .clarinet, difficulty: .beginner, preferredFile: .pdf)
        let queries = SheetMusicQueryBuilder.webQueries(for: request)
        #expect(queries.first == "Für Elise clarinet easy sheet music pdf free public domain")
        #expect(queries.contains("Für Elise clarinet easy sheet music pdf site:mutopiaproject.org"))
        #expect(queries.contains { $0.hasSuffix("site:imslp.org") })
        #expect(queries.count == 1 + SheetMusicCatalog.sources.count)
    }

    @Test func advancedIsTheDefaultAndAddsNoLevelWord() {
        let queries = SheetMusicQueryBuilder.webQueries(for: SheetMusicSearchRequest(title: "Nocturne"))
        #expect(queries.first == "Nocturne sheet music free public domain")
        #expect(SheetMusicDifficulty.intermediate.searchWord == "intermediate")
    }

    @Test func aBlankTitleBuildsNothing() {
        let request = SheetMusicSearchRequest(title: "   ")
        #expect(SheetMusicQueryBuilder.webQueries(for: request).isEmpty)
        #expect(SheetMusicQueryBuilder.sourceSearchURLs(for: request).isEmpty)
    }

    @Test func mutopiaSearchPageIsBuiltWithTheInstrument() throws {
        let results = SheetMusicQueryBuilder.sourceSearchURLs(for: SheetMusicSearchRequest(title: "ode to joy", instrument: .piano))
        let mutopia = try #require(results.first { $0.source == SheetMusicCatalog.mutopia })
        let text = mutopia.url.absoluteString
        #expect(text.hasPrefix("https://www.mutopiaproject.org/cgibin/make-table.cgi?"))
        #expect(text.contains("searchingfor=ode%20to%20joy") || text.contains("searchingfor=ode+to+joy"))
        #expect(text.contains("Instrument=Piano"))
        // The page we open is itself a page, not a download.
        #expect(SheetMusicResultClassifier.classify(mutopia.url) == .linkOnly(.notADirectFile))
    }

    @Test func instrumentWordsAreSet() {
        #expect(SheetMusicInstrument.piano.searchWord == "piano")
        #expect(SheetMusicInstrument.clarinet.mutopiaInstrument == "Clarinet")
    }

    // MARK: Download policy

    @Test func onlyTrustedDirectFilesMayBeDownloaded() {
        #expect(SheetMusicDownloadPolicy.kindToDownload(url("https://www.mutopiaproject.org/ftp/a/a.pdf")) == .success(.pdf))
        #expect(SheetMusicDownloadPolicy.kindToDownload(url("https://random.example/a.pdf")) == .failure(.notAllowedToDownload))
    }

    @Test func headersAreChecked() {
        #expect(SheetMusicDownloadPolicy.validate(kind: .pdf, contentType: "application/pdf; charset=binary", byteCount: 1000) == nil)
        #expect(SheetMusicDownloadPolicy.validate(kind: .pdf, contentType: "text/html", byteCount: 1000) == .unexpectedContentType("text/html"))
        #expect(SheetMusicDownloadPolicy.validate(kind: .pdf, contentType: nil, byteCount: 1000) == .unexpectedContentType(nil))
        #expect(SheetMusicDownloadPolicy.validate(kind: .midi, contentType: "audio/midi", byteCount: SheetMusicDownloadPolicy.maximumBytes + 1) == .tooLarge(bytes: SheetMusicDownloadPolicy.maximumBytes + 1))
        #expect(SheetMusicDownloadPolicy.validate(kind: .midi, contentType: "audio/midi", byteCount: 0) == .emptyFile)
        #expect(SheetMusicDownloadPolicy.validate(kind: .midi, contentType: "audio/midi", byteCount: nil) == nil)
    }

    @Test func savedNamesAreNeverPaths() {
        #expect(SheetMusicDownloadPolicy.safeFileName(for: url("https://x.org/ftp/ode-a4.pdf")) == "ode-a4.pdf")
        #expect(SheetMusicDownloadPolicy.safeFileName(for: url("https://x.org/a%20b%2F..%2Fc.pdf")) == "a_b_.._c.pdf")
        #expect(SheetMusicDownloadPolicy.safeFileName(for: url("https://x.org/")) == "score")
    }
}
