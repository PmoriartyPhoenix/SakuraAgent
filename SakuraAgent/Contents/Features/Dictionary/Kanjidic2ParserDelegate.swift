import Foundation

/// Collects one `DictionaryEntry` per `<character>` in a KANJIDIC2 XML
/// stream: `kanji` is `<literal>`, `reading` is the first on'yomi/kun'yomi
/// reading found, `glosses` are `<meaning>` elements with no `m_lang`
/// attribute (KANJIDIC2 tags non-English meanings with one, e.g.
/// `m_lang="fr"`; the attribute's absence means English), and `grade` is
/// `<misc><grade>` when present — this is what lets kyōiku-kanji
/// enrichment show a real reading/meaning instead of a bare character once
/// this dataset is enabled. See `JMdictParserDelegate`'s header for the
/// shared `nonisolated` rationale.
nonisolated final class Kanjidic2ParserDelegate: NSObject, XMLParserDelegate {
    private(set) var entries: [DictionaryEntry] = []

    private var currentLiteral: String?
    private var currentReading: String?
    private var currentGlosses: [String] = []
    private var currentGrade: Int?
    private var currentMeaningIsEnglish = true
    private var buffer = ""

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        buffer = ""
        switch elementName {
        case "character":
            currentLiteral = nil
            currentReading = nil
            currentGlosses = []
            currentGrade = nil
        case "meaning":
            currentMeaningIsEnglish = attributeDict["m_lang"] == nil
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        buffer += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        defer { buffer = "" }
        let text = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        switch elementName {
        case "literal":
            if currentLiteral == nil, !text.isEmpty { currentLiteral = text }
        case "reading":
            if currentReading == nil, !text.isEmpty { currentReading = text }
        case "grade":
            currentGrade = Int(text)
        case "meaning":
            if currentMeaningIsEnglish, !text.isEmpty { currentGlosses.append(text) }
        case "character":
            if let literal = currentLiteral {
                entries.append(DictionaryEntry(
                    kanji: literal,
                    reading: currentReading ?? "",
                    glosses: currentGlosses,
                    source: .kanjidic,
                    grade: currentGrade
                ))
            }
        default:
            break
        }
    }
}
