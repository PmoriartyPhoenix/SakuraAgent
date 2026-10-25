import Testing
import Foundation
@testable import SakuraAgent

struct JMnedictParserDelegateTests {
    private func parse(_ xml: String) -> [DictionaryEntry] {
        let parser = XMLParser(data: xml.data(using: .utf8)!)
        let delegate = JMnedictParserDelegate()
        parser.delegate = delegate
        parser.parse()
        return delegate.entries
    }

    @Test func parsesPlaceNameTranslation() {
        let xml = """
        <JMnedict>
        <entry>
        <k_ele><keb>東京</keb></k_ele>
        <r_ele><reb>とうきょう</reb></r_ele>
        <trans><name_type>place</name_type><trans_det>Tokyo</trans_det></trans>
        </entry>
        </JMnedict>
        """
        let entries = parse(xml)
        #expect(entries.count == 1)
        #expect(entries[0].kanji == "東京")
        #expect(entries[0].reading == "とうきょう")
        #expect(entries[0].glosses == ["Tokyo"])
        #expect(entries[0].source == .jmnedict)
    }

    @Test func entryWithNoTranslationIsSkipped() {
        let xml = """
        <JMnedict>
        <entry><k_ele><keb>東京</keb></k_ele><r_ele><reb>とうきょう</reb></r_ele></entry>
        </JMnedict>
        """
        #expect(parse(xml).isEmpty)
    }
}
