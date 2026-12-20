import Foundation

nonisolated enum ScoreImportError: Error, Equatable {
    /// The file extension is not a supported score format.
    case unsupportedFileType(String)
    /// The file could not be read.
    case unreadableFile
}

/// Opens a score file of any supported format into a `MusicScore`:
/// MusicXML (`.musicxml`, `.xml`), compressed MusicXML (`.mxl`) and
/// Standard MIDI (`.mid`, `.midi`). Scans and search downloads end here too.
nonisolated struct ScoreImporter {
    static let supportedFileExtensions = ["musicxml", "xml", "mxl", "mid", "midi"]

    private let archiveReader: MXLArchiveReader

    init(archiveReader: MXLArchiveReader = MXLArchiveReader()) {
        self.archiveReader = archiveReader
    }

    /// Reads and imports the file at `url`.
    func importScore(from url: URL, midiPickupQuarterNotes: Double = 0) async throws -> MusicScore {
        guard let data = try? Data(contentsOf: url) else { throw ScoreImportError.unreadableFile }
        return try await importScore(
            data: data,
            fileExtension: url.pathExtension,
            fallbackTitle: url.deletingPathExtension().lastPathComponent,
            midiPickupQuarterNotes: midiPickupQuarterNotes
        )
    }

    /// Imports score bytes whose format is given by `fileExtension`.
    /// - Parameter fallbackTitle: used when the file names no title (MIDI often has none).
    /// - Parameter midiPickupQuarterNotes: for MIDI only, the length of an incomplete first measure.
    func importScore(data: Data, fileExtension: String, fallbackTitle: String, midiPickupQuarterNotes: Double = 0) async throws -> MusicScore {
        switch fileExtension.lowercased() {
        case "musicxml", "xml":
            return try withFallbackTitle(MusicXMLParser.parse(data: data), fallbackTitle)
        case "mxl":
            let xmlData = try await archiveReader.musicXMLData(fromArchive: data)
            return try withFallbackTitle(MusicXMLParser.parse(data: xmlData), fallbackTitle)
        case "mid", "midi":
            let content = try MIDIFileParser.parse(data: data)
            return try MIDIScoreBuilder.buildScore(from: content, fallbackTitle: fallbackTitle, pickupQuarterNotes: midiPickupQuarterNotes)
        default:
            throw ScoreImportError.unsupportedFileType(fileExtension)
        }
    }

    /// Gives an untitled score the file name as its title.
    private func withFallbackTitle(_ score: MusicScore, _ fallbackTitle: String) -> MusicScore {
        guard score.title.isEmpty else { return score }
        var titled = score
        titled.title = fallbackTitle
        return titled
    }
}
