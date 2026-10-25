import Testing
import Foundation
@testable import SakuraAgent

struct Kanjidic2ParserDelegateTests {
    private func parse(_ xml: String) -> [DictionaryEntry] {
        let parser = XMLParser(data: xml.data(using: .utf8)!)
        let delegate = Kanjidic2ParserDelegate()
        parser.delegate = delegate
        parser.parse()
        return delegate.entries
    }

    @Test func parsesLiteralReadingMeaningAndGrade() {
        let xml = """
        <kanjidic2>
        <character>
        <literal>日</literal>
        <misc><grade>1</grade></misc>
        <reading_meaning>
        <rmgroup>
        <reading r_type="ja_on">ニチ</reading>
        <reading r_type="ja_kun">ひ</reading>
        <meaning>day</meaning>
        <meaning>sun</meaning>
        </rmgroup>
        </reading_meaning>
        </character>
        </kanjidic2>
        """
        let entries = parse(xml)
        #expect(entries.count == 1)
        #expect(entries[0].kanji == "日")
        #expect(entries[0].reading == "ニチ")
        #expect(entries[0].glosses == ["day", "sun"])
        #expect(entries[0].grade == 1)
        #expect(entries[0].source == .kanjidic)
    }

    @Test func nonEnglishMeaningsAreExcluded() {
        let xml = """
        <kanjidic2>
        <character>
        <literal>日</literal>
        <reading_meaning>
        <rmgroup>
        <reading r_type="ja_on">ニチ</reading>
        <meaning>day</meaning>
        <meaning m_lang="fr">jour</meaning>
        <meaning m_lang="es">día</meaning>
        </rmgroup>
        </reading_meaning>
        </character>
        </kanjidic2>
        """
        let entries = parse(xml)
        #expect(entries.count == 1)
        #expect(entries[0].glosses == ["day"])
    }

    @Test func characterWithNoGradeHasNilGrade() {
        let xml = """
        <kanjidic2>
        <character>
        <literal>鬱</literal>
        <reading_meaning><rmgroup><meaning>depression</meaning></rmgroup></reading_meaning>
        </character>
        </kanjidic2>
        """
        let entries = parse(xml)
        #expect(entries.count == 1)
        #expect(entries[0].grade == nil)
    }
}
