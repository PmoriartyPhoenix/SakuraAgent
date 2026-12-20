import Foundation

nonisolated enum SheetMusicDifficulty: String, CaseIterable, Equatable, Sendable {
    case beginner
    case intermediate
    case advanced

    /// A search word for the level; Advanced is the default and adds nothing.
    var searchWord: String? {
        switch self {
        case .beginner: return "easy"
        case .intermediate: return "intermediate"
        case .advanced: return nil
        }
    }
}

/// What the user typed plus the choices around it.
nonisolated struct SheetMusicSearchRequest: Equatable, Sendable {
    var title: String
    var instrument: SheetMusicInstrument?
    var difficulty: SheetMusicDifficulty = .advanced
    /// Narrows a web search to files the app can open.
    var preferredFile: SheetMusicFileKind?
}

nonisolated enum SheetMusicQueryBuilder {
    /// The web-search queries for a request: one open query, then one scoped to each known source.
    /// Built only from the request's own fields, never from chat history.
    static func webQueries(for request: SheetMusicSearchRequest) -> [String] {
        let title = request.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return [] }
        var words = [title]
        if let instrument = request.instrument { words.append(instrument.searchWord) }
        if let level = request.difficulty.searchWord { words.append(level) }
        words.append("sheet music")
        if let kind = request.preferredFile { words.append(fileWord(kind)) }
        let base = words.joined(separator: " ")
        return [base + " free public domain"] + SheetMusicCatalog.sources.compactMap { source in
            source.hostSuffixes.first.map { "\(base) site:\($0)" }
        }
    }

    /// Direct source search pages, tried before any web search.
    static func sourceSearchURLs(for request: SheetMusicSearchRequest) -> [(source: SheetMusicSource, url: URL)] {
        let title = request.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return [] }
        return SheetMusicCatalog.sources.compactMap { source in
            source.searchURLBuilder?(title, request.instrument).map { (source, $0) }
        }
    }

    private static func fileWord(_ kind: SheetMusicFileKind) -> String {
        switch kind {
        case .musicXML, .compressedMusicXML: return "musicxml"
        case .midi: return "midi"
        case .pdf: return "pdf"
        case .image: return ""
        }
    }
}
