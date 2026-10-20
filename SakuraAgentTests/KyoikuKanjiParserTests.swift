import Testing
@testable import SakuraAgent

struct KyoikuKanjiParserTests {
    @Test func parsesAllSixGradesFromKanjiLinkStyleHeadings() {
        let result = KyoikuKanjiParser.parseGradesFromHTML(KyoikuKanjiFixtures.validPage)

        #expect(Set(result.keys) == Set(1...6))
        #expect(result[1]?.count == 80)
        #expect(result[2]?.count == 160)
        #expect(result[3]?.count == 200)
    }

    @Test func parsesAllSixGradesFromMEXTStyleHeadings() {
        let result = KyoikuKanjiParser.parseGradesFromHTML(KyoikuKanjiFixtures.validPageMEXTStyle)

        #expect(Set(result.keys) == Set(1...6))
        #expect(result[1]?.count == 80)
        #expect(result[4]?.count == 202)
        #expect(result[6]?.count == 191)
    }

    @Test func gradeWithNoRecognizableBlockIsAbsentFromTheResult() {
        let result = KyoikuKanjiParser.parseGradesFromHTML(KyoikuKanjiFixtures.incompletePage)

        #expect(result[4] == nil)
        #expect(result[5] == nil)
        #expect(result[6] == nil)
        #expect(result[1] != nil)
    }

    @Test func nonCJKTextAroundHeadingsIsIgnored() {
        let html = "<h2>Grade 1</h2><p>abc 123 漢字 xyz</p><h2>Grade 2</h2><p>字</p>"
        let result = KyoikuKanjiParser.parseGradesFromHTML(html)

        #expect(result[1] == "漢字")
        #expect(result[2] == "字")
    }

    @Test func htmlTagsAreStrippedBeforeExtraction() {
        let html = "<h2>Grade 1</h2><p><b>漢</b><i>字</i></p>"
        let result = KyoikuKanjiParser.parseGradesFromHTML(html)

        #expect(result[1] == "漢字")
    }

    @Test func aLaterShorterRepeatOfTheSameGradeDoesNotReplaceALongerEarlierFind() {
        let html = "<h2>Grade 1</h2><p>漢字読書</p><h2>Grade 2</h2><p>一</p><h2>Grade 1</h2><p>一</p>"
        let result = KyoikuKanjiParser.parseGradesFromHTML(html)

        #expect(result[1] == "漢字読書")
    }

    @Test func noRecognizableHeadingsReturnsAnEmptyResult() {
        let result = KyoikuKanjiParser.parseGradesFromHTML("<p>no headings here, just 漢字</p>")

        #expect(result.isEmpty)
    }
}
