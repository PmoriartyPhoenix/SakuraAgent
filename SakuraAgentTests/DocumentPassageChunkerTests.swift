import Testing
@testable import SakuraAgent

struct DocumentPassageChunkerTests {
    private let longText = Array(1...60).map { "Sentence number \($0) talks about something interesting." }.joined(separator: " ")

    @Test func emptyTextProducesNoPassages() {
        #expect(DocumentPassageChunker.chunk("") == [])
    }

    @Test func shortTextProducesOnePassage() {
        let passages = DocumentPassageChunker.chunk("Just one short sentence here.")
        #expect(passages.count == 1)
    }

    @Test func longTextProducesMultipleOverlappingPassages() {
        let passages = DocumentPassageChunker.chunk(longText, wordsPerPassage: 30, wordOverlap: 10)

        #expect(passages.count > 1)
        // Consecutive passages share at least one sentence due to the overlap.
        let first = passages[0]
        let second = passages[1]
        let firstSentences = Set(first.split(separator: "."))
        let secondSentences = Set(second.split(separator: "."))
        #expect(!firstSentences.isDisjoint(with: secondSentences))
    }

    @Test func passagesDoNotSplitMidSentence() {
        let passages = DocumentPassageChunker.chunk(longText, wordsPerPassage: 30, wordOverlap: 10)
        for passage in passages {
            #expect(passage.hasSuffix("."))
        }
    }
}
