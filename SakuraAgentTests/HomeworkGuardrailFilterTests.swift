import Testing
@testable import SakuraAgent

struct HomeworkGuardrailFilterTests {
    private let guardrail = HomeworkGuardrailFilter()

    @Test func hintWithoutTheAnswerPassesThroughUnchanged() {
        let hint = "Check whether you added both sides the same way."
        let filtered = guardrail.filterHint(hint, correctAnswer: "x = 3", language: .english)
        #expect(filtered == hint)
    }

    @Test func hintContainingTheExactAnswerIsRedacted() {
        let hint = "The answer is x = 3, try double-checking your subtraction."
        let filtered = guardrail.filterHint(hint, correctAnswer: "x = 3", language: .english)
        #expect(filtered == HomeworkGuardrailFilter.fallbackHint(language: .english))
    }

    @Test func detectionIsCaseInsensitive() {
        let hint = "It's X = 3 if you check your work."
        let filtered = guardrail.filterHint(hint, correctAnswer: "x = 3", language: .english)
        #expect(filtered == HomeworkGuardrailFilter.fallbackHint(language: .english))
    }

    @Test func detectionIgnoresSurroundingWhitespaceInTheAnswer() {
        let hint = "It's x = 3 if you check your work."
        let filtered = guardrail.filterHint(hint, correctAnswer: "  x = 3  ", language: .english)
        #expect(filtered == HomeworkGuardrailFilter.fallbackHint(language: .english))
    }

    @Test func emptyCorrectAnswerNeverTriggersARedaction() {
        let hint = "Try reviewing your last step again."
        let filtered = guardrail.filterHint(hint, correctAnswer: "", language: .english)
        #expect(filtered == hint)
    }

    @Test func japaneseFallbackIsNotTheEnglishOne() {
        #expect(HomeworkGuardrailFilter.fallbackHint(language: .japanese) != HomeworkGuardrailFilter.fallbackHint(language: .english))
    }
}
