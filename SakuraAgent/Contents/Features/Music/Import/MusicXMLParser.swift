import Foundation

nonisolated enum MusicXMLParserError: Error, Equatable {
    /// The data is not well-formed XML.
    case malformedXML(String)
    /// The XML parsed but held no `<part>` (for example a timewise score or another format).
    case noParts
}

/// Turns MusicXML data into a `MusicScore`. Compressed `.mxl` files are not
/// handled yet; unzip them first (see the Music plan).
nonisolated enum MusicXMLParser {
    static func parse(data: Data) throws -> MusicScore {
        let parser = XMLParser(data: data)
        let delegate = MusicXMLParserDelegate()
        parser.delegate = delegate
        // Never fetch DTDs or external entities from a score file.
        parser.shouldResolveExternalEntities = false

        guard parser.parse() else {
            throw MusicXMLParserError.malformedXML(parser.parserError?.localizedDescription ?? "unknown error")
        }
        guard !delegate.parts.isEmpty else { throw MusicXMLParserError.noParts }

        return MusicScore(
            title: delegate.title,
            composer: delegate.composer,
            parts: delegate.parts,
            initialTempoBeatsPerMinute: delegate.initialTempo
        )
    }
}
