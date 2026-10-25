import Testing
import Foundation
@testable import SakuraAgent

struct JMdictParserDelegateTests {
    private func parse(_ xml: String) -> [DictionaryEntry] {
        let parser = XMLParser(data: xml.data(using: .utf8)!)
        let delegate = JMdictParserDelegate()
        parser.delegate = delegate
        parser.parse()
        return delegate.entries
    }

    @Test func parsesKanjiReadingAndGlosses() {
        let xml = """
        <JMdict>
        <entry>
        <ent_seq>1000050</ent_seq>
        <k_ele><keb>明白</keb></k_ele>
        <r_ele><reb>めいはく</reb></r_ele>
        <sense><gloss>obvious</gloss><gloss>clear</gloss></sense>
        </entry>
        </JMdict>
        """
        let entries = parse(xml)
        #expect(entries.count == 1)
        #expect(entries[0].kanji == "明白")
        #expect(entries[0].reading == "めいはく")
        #expect(entries[0].glosses == ["obvious", "clear"])
        #expect(entries[0].source == .jmdict)
    }

    @Test func keepsOnlyTheFirstKanjiFormAndReading() {
        let xml = """
        <JMdict>
        <entry>
        <k_ele><keb>一つ</keb></k_ele>
        <k_ele><keb>1つ</keb></k_ele>
        <r_ele><reb>ひとつ</reb></r_ele>
        <r_ele><reb>ヒトツ</reb></r_ele>
        <sense><gloss>one</gloss></sense>
        </entry>
        </JMdict>
        """
        let entries = parse(xml)
        #expect(entries.count == 1)
        #expect(entries[0].kanji == "一つ")
        #expect(entries[0].reading == "ひとつ")
    }

    @Test func kanaOnlyEntryHasEmptyKanji() {
        let xml = """
        <JMdict>
        <entry>
        <r_ele><reb>ありがとう</reb></r_ele>
        <sense><gloss>thank you</gloss></sense>
        </entry>
        </JMdict>
        """
        let entries = parse(xml)
        #expect(entries.count == 1)
        #expect(entries[0].kanji.isEmpty)
        #expect(entries[0].reading == "ありがとう")
    }

    @Test func entryWithNoGlossesIsSkipped() {
        let xml = """
        <JMdict>
        <entry>
        <k_ele><keb>何か</keb></k_ele>
        <r_ele><reb>なにか</reb></r_ele>
        </entry>
        </JMdict>
        """
        #expect(parse(xml).isEmpty)
    }

    @Test func multipleEntriesAllParse() {
        let xml = """
        <JMdict>
        <entry><r_ele><reb>一</reb></r_ele><sense><gloss>one</gloss></sense></entry>
        <entry><r_ele><reb>二</reb></r_ele><sense><gloss>two</gloss></sense></entry>
        </JMdict>
        """
        #expect(parse(xml).count == 2)
    }
}
