import Foundation

/// Collects `DictionaryEntry` values out of a JMnedict (place/personal
/// names) XML stream — same shape as `JMdictParserDelegate`, but names use
/// `<trans_det>` for their English gloss instead of `<gloss>`. See that
/// type's header for the `nonisolated`/first-kanji-form rationale, which
/// applies identically here.
nonisolated final class JMnedictParserDelegate: NSObject, XMLParserDelegate {
    private(set) var entries: [DictionaryEntry] = []

    private var currentKanji: String?
    private var currentReading: String?
    private var currentGlosses: [String] = []
    private var buffer = ""

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        buffer = ""
        if elementName == "entry" {
            currentKanji = nil
            currentReading = nil
            currentGlosses = []
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        buffer += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        defer { buffer = "" }
        let text = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        switch elementName {
        case "keb":
            if currentKanji == nil, !text.isEmpty { currentKanji = text }
        case "reb":
            if currentReading == nil, !text.isEmpty { currentReading = text }
        case "trans_det":
            if !text.isEmpty { currentGlosses.append(text) }
        case "entry":
            if let reading = currentReading, !currentGlosses.isEmpty {
                entries.append(DictionaryEntry(kanji: currentKanji ?? "", reading: reading, glosses: currentGlosses, source: .jmnedict, grade: nil))
            }
        default:
            break
        }
    }
}
