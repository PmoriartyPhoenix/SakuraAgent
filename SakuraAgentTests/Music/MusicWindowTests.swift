import Testing
import Foundation
@testable import SakuraAgent

private func isolatedSettings() -> MusicSettings {
    MusicSettings(defaults: UserDefaults(suiteName: "MusicWindowTests-\(UUID().uuidString)")!)
}

private struct FixedSizeProbe: SheetMusicSizeProbing {
    let size: Int64?
    func byteCount(of url: URL) async -> Int64? { size }
}

@MainActor
struct MusicWindowTests {
    // MARK: Settings

    @Test func settingsStartWithSafeDefaults() {
        let settings = isolatedSettings()
        #expect(!settings.allowsAutomaticTranscription)
        #expect(settings.tempoPercent == 100)
        #expect(settings.countInSeconds == 2)
        #expect(!settings.waitForMe)
        #expect(settings.hintLevel == .pitchName)
        #expect(settings.promptsToTuneFirst)
        #expect(settings.defaultInstrument == .piano)
    }

    @Test func settingsAreKeptAndStayInRange() {
        let settings = isolatedSettings()
        settings.tempoPercent = 20
        #expect(settings.tempoPercent == 50)
        settings.tempoPercent = 75
        #expect(settings.tempoPercent == 75)
        settings.countInSeconds = 99
        #expect(settings.countInSeconds == 6)
        settings.hintLevel = .checkOnly
        settings.defaultInstrument = .clarinet
        settings.promptsToTuneFirst = false
        #expect(settings.hintLevel == .checkOnly)
        #expect(settings.defaultInstrument == .clarinet)
        #expect(!settings.promptsToTuneFirst)
        // Only piano and clarinet can be the default.
        settings.defaultInstrument = .auto
        #expect(settings.defaultInstrument == .piano)
    }

    @Test func playAlongStartsFromTheSettings() {
        let settings = isolatedSettings()
        settings.tempoPercent = 80
        settings.countInSeconds = 4
        settings.waitForMe = true
        let run = settings.playAlongSettings
        #expect(run.tempoScale == 0.8)
        #expect(run.countInSeconds == 4)
        #expect(run.waitForMe)
    }

    // MARK: Window

    @Test func transcribeIsOnlyOfferedWhenAllowed() {
        let settings = isolatedSettings()
        let model = MusicWindowModel(settings: settings)
        #expect(!model.availableTabs.contains(.transcribe))
        settings.allowsAutomaticTranscription = true
        #expect(model.availableTabs.contains(.transcribe))
        #expect(model.availableTabs.contains(.tune))
    }

    @Test func tuningIsSuggestedOnceUnlessTurnedOff() {
        let settings = isolatedSettings()
        let model = MusicWindowModel(settings: settings)
        #expect(model.shouldSuggestTuning)
        model.dismissTunePrompt()
        #expect(!model.shouldSuggestTuning)

        let tuned = MusicWindowModel(settings: settings)
        tuned.goToTuner()
        #expect(tuned.tab == .tune)
        #expect(!tuned.shouldSuggestTuning)

        settings.promptsToTuneFirst = false
        #expect(!MusicWindowModel(settings: settings).shouldSuggestTuning)
    }

    @Test func aSampleOpensIntoPlayAlong() async throws {
        let model = MusicWindowModel(settings: isolatedSettings())
        model.tab = .find
        let sample = try #require(BundledSampleScores.all.last)
        await model.openSample(sample)
        #expect(model.tab == .playAlong)
        #expect(model.score != nil)
        #expect(model.scoreVersion == 1)
    }

    @Test func aBadFileGivesAMessageAndKeepsThePiece() async {
        let model = MusicWindowModel(settings: isolatedSettings())
        await model.open(file: URL(fileURLWithPath: "/nonexistent/piece.mid"))
        #expect(model.message != nil)
        #expect(model.score == nil)
    }

    @Test func aDownloadedPictureGoesToScanning() {
        let model = MusicWindowModel(settings: isolatedSettings())
        let file = URL(fileURLWithPath: "/tmp/page.png")
        model.handle(.needsScanning(file))
        #expect(model.tab == .scan)
        #expect(model.fileToScan == file)
    }

    @Test func everyListeningPartIsMarkedSoClosingStopsTheMicrophone() {
        #expect(MusicTab.allCases.filter(\.usesMicrophone) == [.playAlong, .learnToWrite, .transcribe, .tune])
    }

    // MARK: Find

    private func finder(_ results: [SearchResult]) -> SheetMusicFinder {
        SheetMusicFinder(webSearch: { _, _ in results })
    }

    @Test func aTrustedFileAsksForConfirmationWithHostAndSize() async throws {
        let url = try #require(URL(string: "https://www.mutopiaproject.org/ftp/a/ode.mid"))
        let model = FindSheetMusicModel(
            finder: finder([SearchResult(title: "Ode", url: url, snippet: "")]),
            sizeProbe: FixedSizeProbe(size: 2_000_000), openInBrowser: { _ in }
        )
        model.query = "Ode to Joy"
        await model.search(instrument: .piano)
        let result = try #require(model.outcome?.results.first)
        await model.open(result)
        #expect(model.pending?.host == "www.mutopiaproject.org")
        #expect(model.pending?.byteCount == 2_000_000)
        model.cancelDownload()
        #expect(model.pending == nil)
    }

    @Test func aLinkOnlyResultOpensTheBrowserAndNeverDownloads() async throws {
        let url = try #require(URL(string: "https://shop.example/ode"))
        var opened: [URL] = []
        let model = FindSheetMusicModel(
            finder: finder([SearchResult(title: "Ode", url: url, snippet: "")]),
            sizeProbe: FixedSizeProbe(size: 1), openInBrowser: { opened.append($0) }
        )
        model.query = "Ode"
        await model.search(instrument: nil)
        await model.open(try #require(model.outcome?.results.first))
        #expect(opened == [url])
        #expect(model.pending == nil)
    }

    @Test func nothingHappensWithoutConfirming() async {
        let model = FindSheetMusicModel(finder: finder([]), sizeProbe: FixedSizeProbe(size: nil), openInBrowser: { _ in })
        let result = await model.confirmDownload()
        #expect(result == nil)
    }

    @Test func emptyAndFailedSearchesSayWhy() async {
        let empty = FindSheetMusicModel(finder: finder([]), sizeProbe: FixedSizeProbe(size: nil), openInBrowser: { _ in })
        empty.query = "zzz"
        await empty.search(instrument: nil)
        #expect(empty.message != nil)

        struct Down: Error {}
        let broken = FindSheetMusicModel(
            finder: SheetMusicFinder(webSearch: { _, _ in throw Down() }), sizeProbe: FixedSizeProbe(size: nil), openInBrowser: { _ in }
        )
        broken.query = "Ode"
        await broken.search(instrument: .clarinet)
        #expect(broken.outcome?.webSearchUnavailable == true)
        #expect(broken.message != nil)
        #expect(broken.canSearch)
    }

    @Test func blankQueriesCannotBeSearched() {
        let model = FindSheetMusicModel(finder: finder([]), sizeProbe: FixedSizeProbe(size: nil), openInBrowser: { _ in })
        model.query = "   "
        #expect(!model.canSearch)
    }

    @Test func sizesAreShownInPlainUnits() {
        #expect(FindSheetMusicModel.sizeText(nil).contains("25"))
        #expect(!FindSheetMusicModel.sizeText(2_000_000).isEmpty)
    }

    @Test func theSizeProbeNeverContactsUntrustedAddresses() async throws {
        let size = await SheetMusicSizeProbe().byteCount(of: try #require(URL(string: "http://127.0.0.1:9/a.pdf")))
        #expect(size == nil)
    }
}
