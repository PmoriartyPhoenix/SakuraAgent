import Foundation

/// Collects `DictionaryEntry` values out of a JMdict XML stream. `nonisolated`
/// — same reasoning as `ProcessOutputLine`: `XMLParser` calls its delegate
/// synchronously on whatever (background) thread `parse()` runs on, so this
/// can't be pinned to the main actor like this project's types default to.
///
/// Simplification, deliberate: JMdict entries can carry several kanji
/// forms, several readings, and several senses each with their own part of
/// speech. This keeps only the *first* kanji form and first reading (the
/// most common ones) but gathers glosses across every `<sense>` — enough
/// for a lookup-assist feature, not a full multi-sense renderer.
nonisolated final class JMdictParserDelegate: NSObject, XMLParserDelegate {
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
        case "gloss":
            if !text.isEmpty { currentGlosses.append(text) }
        case "entry":
            if let reading = currentReading, !currentGlosses.isEmpty {
                entries.append(DictionaryEntry(kanji: currentKanji ?? "", reading: reading, glosses: currentGlosses, source: .jmdict, grade: nil))
            }
        default:
            break
        }
    }
}
