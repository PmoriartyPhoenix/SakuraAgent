import Foundation
import Observation

/// A file the person is being asked to confirm: where it comes from and how big it is.
struct PendingSheetMusicDownload: Equatable, Identifiable {
    let result: SheetMusicResult
    let host: String
    /// Nil when the server did not say; the app's own limit still applies.
    let byteCount: Int64?
    var id: URL { result.url }
}

/// What opening a found file produced.
enum FoundSheetMusicOutcome: Equatable {
    /// A score file, ready to show.
    case score(MusicScore)
    /// A PDF or picture that has to be scanned to become a score.
    case needsScanning(URL)
}

/// The "Find sheet music" box: searches, shows each result as Open or Link only, and downloads a file only after
/// the person has seen its host and size and said yes. Nothing is downloaded or opened by itself.
@MainActor
@Observable
final class FindSheetMusicModel {
    var query = ""
    var difficulty = SheetMusicDifficulty.advanced
    private(set) var outcome: SheetMusicFindOutcome?
    private(set) var isSearching = false
    private(set) var pending: PendingSheetMusicDownload?
    private(set) var isDownloading = false
    private(set) var message: String?

    private let finder: SheetMusicFinder
    private let downloader: SheetMusicDownloader
    private let importer: ScoreImporter
    private let sizeProbe: any SheetMusicSizeProbing
    private let openInBrowser: (URL) -> Void

    init(
        finder: SheetMusicFinder,
        downloader: SheetMusicDownloader = SheetMusicDownloader(destinationFolder: FindSheetMusicModel.defaultDownloadFolder),
        importer: ScoreImporter = ScoreImporter(),
        sizeProbe: any SheetMusicSizeProbing = SheetMusicSizeProbe(),
        openInBrowser: @escaping (URL) -> Void
    ) {
        self.finder = finder
        self.downloader = downloader
        self.importer = importer
        self.sizeProbe = sizeProbe
        self.openInBrowser = openInBrowser
    }

    nonisolated static var defaultDownloadFolder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("SakuraAgent/Music/Downloaded", isDirectory: true)
    }

    var canSearch: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSearching }

    func search(instrument: SheetMusicInstrument?) async {
        let title = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !isSearching else { return }
        isSearching = true
        message = nil
        pending = nil
        let found = await finder.find(SheetMusicSearchRequest(title: title, instrument: instrument, difficulty: difficulty))
        outcome = found
        isSearching = false
        if found.webSearchUnavailable {
            message = appString("Web search is not running, so only the sources' own search pages are shown. You can also open a file from your Mac.")
        } else if found.results.isEmpty {
            message = appString("Nothing was found. Try the composer's name, or use a source's search page below.")
        }
    }

    /// Open: for a trusted direct file, ask first (host and size). A link-only result opens in the browser instead.
    func open(_ result: SheetMusicResult) async {
        guard case .download = result.access else {
            openInBrowser(result.url)
            return
        }
        let size = await sizeProbe.byteCount(of: result.url)
        pending = PendingSheetMusicDownload(result: result, host: result.host, byteCount: size)
    }

    func openSourcePage(_ url: URL) { openInBrowser(url) }

    func cancelDownload() { pending = nil }

    /// The person confirmed: fetch the file and turn it into something to show.
    func confirmDownload() async -> FoundSheetMusicOutcome? {
        guard let item = pending, !isDownloading else { return nil }
        pending = nil
        isDownloading = true
        defer { isDownloading = false }
        do {
            let file = try await downloader.download(item.result.url)
            switch file.kind {
            case .pdf, .image:
                return .needsScanning(file.fileURL)
            case .musicXML, .compressedMusicXML, .midi:
                var score = try await importer.importScore(from: file.fileURL)
                if score.title.isEmpty { score.title = item.result.title }
                return .score(score)
            }
        } catch let SheetMusicDownloadError.refused(refusal) {
            message = Self.message(for: refusal)
        } catch SheetMusicDownloadError.badStatus {
            message = appString("The site did not give the file. Try another result.")
        } catch {
            message = appString("The file could not be downloaded or opened. Nothing was changed.")
        }
        return nil
    }

    static func message(for refusal: SheetMusicDownloadRefusal) -> String {
        switch refusal {
        case .notAllowedToDownload: return appString("This file is not one SakuraAgent will download.")
        case .tooLarge: return appString("This file is larger than the 25 MB limit, so it was not downloaded.")
        case .unexpectedContentType: return appString("The site sent something other than a score, so it was not saved.")
        case .emptyFile: return appString("The file was empty.")
        }
    }

    /// "About 1.2 MB", or the app's limit when the size is unknown.
    static func sizeText(_ byteCount: Int64?) -> String {
        guard let byteCount else { return appString("Size not given (the app refuses more than 25 MB)") }
        return ByteCountFormatter.string(fromByteCount: byteCount, countStyle: .file)
    }
}
