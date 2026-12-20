import Foundation

/// The kind of file a sheet-music link points at, and what the app does with it.
nonisolated enum SheetMusicFileKind: String, Equatable, Sendable, CaseIterable {
    case musicXML
    case compressedMusicXML
    case midi
    case pdf
    case image

    /// The kind a URL's file extension names, or nil when it is not a file the app can open.
    static func kind(of url: URL) -> SheetMusicFileKind? {
        switch url.pathExtension.lowercased() {
        case "musicxml", "xml": return .musicXML
        case "mxl": return .compressedMusicXML
        case "mid", "midi": return .midi
        case "pdf": return .pdf
        case "png", "jpg", "jpeg", "tif", "tiff": return .image
        default: return nil
        }
    }

    /// Content types a server may legitimately send for this kind of file.
    var acceptedContentTypes: [String] {
        switch self {
        case .musicXML: return ["application/vnd.recordare.musicxml+xml", "application/xml", "text/xml"]
        case .compressedMusicXML: return ["application/vnd.recordare.musicxml", "application/zip", "application/octet-stream"]
        case .midi: return ["audio/midi", "audio/mid", "audio/x-midi", "application/x-midi", "application/octet-stream"]
        case .pdf: return ["application/pdf"]
        case .image: return ["image/png", "image/jpeg", "image/tiff"]
        }
    }

    /// MusicXML and MIDI are imported as notes; PDFs and images go to the scanner.
    var isImportedDirectly: Bool {
        switch self {
        case .musicXML, .compressedMusicXML, .midi: return true
        case .pdf, .image: return false
        }
    }
}

/// A place sheet music can be found. Only sources whose real file locations were
/// confirmed are marked downloadable; every other source is link-only.
nonisolated struct SheetMusicSource: Equatable, Sendable, Identifiable {
    let id: String
    let displayName: String
    /// Hosts (and their subdomains) that belong to this source.
    let hostSuffixes: [String]
    /// Direct files are only downloaded from this path prefix on the host, nil when none are.
    let downloadPathPrefix: String?
    /// What the source says about its own licensing. The app does not verify it.
    let licenseNote: String
    /// How to open the source's own search page for a title, nil when it has none we rely on.
    let searchURLBuilder: (@Sendable (String, SheetMusicInstrument?) -> URL?)?

    static func == (lhs: SheetMusicSource, rhs: SheetMusicSource) -> Bool { lhs.id == rhs.id }

    var allowsDirectDownload: Bool { downloadPathPrefix != nil }

    func owns(host: String) -> Bool {
        hostSuffixes.contains { host == $0 || host.hasSuffix(".\($0)") }
    }
}

nonisolated enum SheetMusicInstrument: String, CaseIterable, Equatable, Sendable {
    case piano
    case clarinet

    /// The word search engines and Mutopia use for the instrument.
    var searchWord: String {
        switch self {
        case .piano: return "piano"
        case .clarinet: return "clarinet"
        }
    }

    /// Mutopia's "Instrument" filter value.
    var mutopiaInstrument: String {
        switch self {
        case .piano: return "Piano"
        case .clarinet: return "Clarinet"
        }
    }
}

nonisolated enum SheetMusicCatalog {
    /// Mutopia Project: public-domain classical, with MIDI and PDF files at
    /// `https://www.mutopiaproject.org/ftp/<composer>/<piece>/<piece>.mid|-a4.pdf` (confirmed 2026-12-20).
    static let mutopia = SheetMusicSource(
        id: "mutopia",
        displayName: "Mutopia Project",
        hostSuffixes: ["mutopiaproject.org"],
        downloadPathPrefix: "/ftp/",
        licenseNote: "Mutopia lists its pieces as public domain or Creative Commons. That is the site's claim, not checked here.",
        searchURLBuilder: { title, instrument in
            var components = URLComponents(string: "https://www.mutopiaproject.org/cgibin/make-table.cgi")
            var items = [URLQueryItem(name: "searchingfor", value: title)]
            if let instrument { items.append(URLQueryItem(name: "Instrument", value: instrument.mutopiaInstrument)) }
            components?.queryItems = items
            return components?.url
        }
    )

    /// OpenScore (CC0). Its GitHub repositories hold MuseScore `.mscx` files, not MusicXML,
    /// and MusicXML downloads on musescore.com need a login, so it is link-only.
    static let openScore = SheetMusicSource(
        id: "openscore",
        displayName: "OpenScore",
        hostSuffixes: ["musescore.com", "github.com"],
        downloadPathPrefix: nil,
        licenseNote: "OpenScore scores are released under CC0, according to its own repositories.",
        searchURLBuilder: nil
    )

    /// IMSLP: downloads need a click-through acceptance and licenses differ by file, so link-only.
    static let imslp = SheetMusicSource(
        id: "imslp",
        displayName: "IMSLP",
        hostSuffixes: ["imslp.org"],
        downloadPathPrefix: nil,
        licenseNote: "IMSLP licenses vary by file. Check the page before using a score.",
        searchURLBuilder: nil
    )

    static let sources: [SheetMusicSource] = [mutopia, openScore, imslp]

    /// Stores that sell sheet music. Results here are never opened inside the app.
    static let commercialHostSuffixes: [String] = [
        "musicnotes.com", "sheetmusicplus.com", "sheetmusicdirect.com", "virtualsheetmusic.com",
        "sheetmusic.com", "scribd.com", "amazon.com", "ebay.com", "etsy.com", "alfred.com", "halleonard.com"
    ]

    static func source(forHost host: String) -> SheetMusicSource? {
        sources.first { $0.owns(host: host.lowercased()) }
    }

    static func isCommercial(host: String) -> Bool {
        let lowered = host.lowercased()
        return commercialHostSuffixes.contains { lowered == $0 || lowered.hasSuffix(".\($0)") }
    }
}
