import Testing
@testable import SakuraAgent

struct ReplyLineBreakFormatterTests {
    @Test func singleLineBreaksBecomeHardBreaks() {
        #expect(ReplyLineBreakFormatter.format("a\nb\nc") == "a  \nb  \nc")
    }

    @Test func blankLinesAreKept() {
        #expect(ReplyLineBreakFormatter.format("a\n\nb") == "a\n\nb")
    }

    @Test func longDashBecomesHorizontalRuleWithBlankLines() {
        #expect(ReplyLineBreakFormatter.format("a\n⸻\nb") == "a\n\n---\n\nb")
    }

    @Test func fencedCodeIsUntouched() {
        let code = "```\nx\ny\n```"
        #expect(ReplyLineBreakFormatter.format(code) == code)
    }

    @Test func textWithoutBreaksIsUnchanged() {
        #expect(ReplyLineBreakFormatter.format("hello") == "hello")
    }
}
