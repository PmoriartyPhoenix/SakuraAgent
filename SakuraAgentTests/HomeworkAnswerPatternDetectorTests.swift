import Testing
@testable import SakuraAgent

struct HomeworkAnswerPatternDetectorTests {
    @Test func detectsAnEquationStatedWithAnAnswerInEnglish() {
        #expect(HomeworkAnswerPatternDetector.detects("2x + 3 = 11, x = 4", language: .english))
    }

    @Test func detectsAnEquationStatedWithAnAnswerInJapanese() {
        #expect(HomeworkAnswerPatternDetector.detects("2x + 3 = 11、x = 4", language: .japanese))
    }

    @Test func doesNotDetectAPlainEquationWithNoStatedAnswer() {
        #expect(!HomeworkAnswerPatternDetector.detects("2x + 3 = 11", language: .english))
    }

    @Test func detectsAQuestionStatedWithAnAnswerInEnglish() {
        #expect(HomeworkAnswerPatternDetector.detects("What's the capital of France? Is it Lyon?", language: .english))
    }

    @Test func doesNotDetectAPlainQuestionWithNoStatedAnswer() {
        #expect(!HomeworkAnswerPatternDetector.detects("What's the capital of France?", language: .english))
    }

    @Test func detectsAnExplicitCheckMyAnswerPhraseInEnglish() {
        #expect(HomeworkAnswerPatternDetector.detects("Check my answer: the area is 20.", language: .english))
    }

    @Test func detectsAnExplicitCheckMyAnswerPhraseInJapanese() {
        #expect(HomeworkAnswerPatternDetector.detects("これで合ってる？面積は20です。", language: .japanese))
    }

    @Test func doesNotDetectOrdinaryTeachingConversation() {
        #expect(!HomeworkAnswerPatternDetector.detects("I don't understand how to start this problem.", language: .english))
    }

    @Test func splitFindsTheProblemAndAnswerAroundTheLastEquals() {
        let split = HomeworkAnswerPatternDetector.split("2x + 3 = 11, x = 4")
        #expect(split.problem == "2x + 3 = 11")
        #expect(split.answer == "x = 4")
    }

    @Test func splitFallsBackToTheWholeMessageWhenNoEqualsIsFound() {
        let split = HomeworkAnswerPatternDetector.split("What's the capital of France? Is it Lyon?")
        #expect(split.problem == "What's the capital of France? Is it Lyon?")
        #expect(split.answer.isEmpty)
    }

    @Test func splitFallsBackToTheWholeMessageWhenOnlyOneEqualsIsFound() {
        let split = HomeworkAnswerPatternDetector.split("2x + 3 = 11")
        #expect(split.problem == "2x + 3 = 11")
        #expect(split.answer.isEmpty)
    }
}
