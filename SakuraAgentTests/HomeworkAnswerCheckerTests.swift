import Testing
@testable import SakuraAgent

struct HomeworkAnswerCheckerTests {
    /// Every test here exercises the pre-existing LLM-based check path for
    /// non-math problems, so `mathExtractor` always reports "not math" —
    /// without this, the real default `MathExpressionExtractor()` would
    /// attempt a genuine network call on every single test (its `extract`
    /// call fails harmlessly offline and falls through to the LLM path
    /// either way, but a unit test should never depend on that; the
    /// deterministic math path itself is covered separately in
    /// `HomeworkAnswerCheckerMathTests.swift`).
    private static let notMathReply = #"{"is_math": false, "kind": "none", "expression": "", "variable": "", "latex": ""}"#

    private func makeChecker(_ client: FakeHomeworkCheckerInferenceClient) -> HomeworkAnswerChecker {
        HomeworkAnswerChecker(
            client: client,
            mathExtractor: MathExpressionExtractor(client: FakeMathExpressionExtractionInferenceClient(behavior: .reply(Self.notMathReply)))
        )
    }

    @Test func correctVerdictIsParsed() async {
        let client = FakeHomeworkCheckerInferenceClient(behavior: .reply(#"{"correct_answer":"x = 3","verdict":"correct","hint":"Nice work checking your steps.","confidence":"high"}"#))
        let checker = makeChecker(client)

        let result = await checker.check(problem: "x - 1 = 2", studentAnswer: "x = 3", language: .english)

        #expect(result.verdict == .correct)
        #expect(result.isConfident)
        // A correct answer is always confirmed with praise, not the model's own hint.
        #expect(HomeworkAnswerChecker.correctPraises(language: .english).contains(result.hint))
    }

    @Test func notYetVerdictIsParsed() async {
        let client = FakeHomeworkCheckerInferenceClient(behavior: .reply(#"{"correct_answer":"x = 3","verdict":"not_yet","hint":"Check the sign when you move terms.","confidence":"high"}"#))
        let checker = makeChecker(client)

        let result = await checker.check(problem: "x - 1 = 2", studentAnswer: "x = -3", language: .english)

        #expect(result.verdict == .notYet)
    }

    @Test func theCorrectAnswerNeverAppearsOnTheResultType() async {
        // HomeworkCheckResult structurally has no field for it — this test
        // documents that guarantee rather than exercising new behavior.
        let client = FakeHomeworkCheckerInferenceClient(behavior: .reply(#"{"correct_answer":"x = 3","verdict":"correct","hint":"Good.","confidence":"high"}"#))
        let checker = makeChecker(client)

        let result = await checker.check(problem: "x - 1 = 2", studentAnswer: "x = 3", language: .english)

        #expect(result.hint != "x = 3")
    }

    @Test func aHintThatLeaksTheAnswerIsRedactedByTheGuardrail() async {
        let client = FakeHomeworkCheckerInferenceClient(behavior: .reply(#"{"correct_answer":"x = 3","verdict":"not_yet","hint":"The answer is x = 3 — try again.","confidence":"high"}"#))
        let checker = makeChecker(client)

        let result = await checker.check(problem: "x - 1 = 2", studentAnswer: "x = 5", language: .english)

        #expect(result.hint == HomeworkGuardrailFilter.fallbackHint(language: .english))
    }

    @Test func lowConfidenceIsSurfaced() async {
        let client = FakeHomeworkCheckerInferenceClient(behavior: .reply(#"{"correct_answer":"x = 3","verdict":"correct","hint":"Looks right.","confidence":"low"}"#))
        let checker = makeChecker(client)

        let result = await checker.check(problem: "x - 1 = 2", studentAnswer: "x = 3", language: .english)

        #expect(!result.isConfident)
    }

    @Test func reasoningWrappedInThinkTagsIsStrippedBeforeParsing() async {
        let client = FakeHomeworkCheckerInferenceClient(behavior: .reply(#"<think>Let me work through this step by step...</think>{"correct_answer":"x = 3","verdict":"correct","hint":"Good.","confidence":"high"}"#))
        let checker = makeChecker(client)

        let result = await checker.check(problem: "x - 1 = 2", studentAnswer: "x = 3", language: .english)

        #expect(result.verdict == .correct)
    }

    @Test func invalidJSONFallsBackToTheLowConfidenceNote() async {
        let client = FakeHomeworkCheckerInferenceClient(behavior: .reply("not json"))
        let checker = makeChecker(client)

        let result = await checker.check(problem: "x - 1 = 2", studentAnswer: "x = 3", language: .english)

        #expect(!result.isConfident)
        #expect(result.hint == HomeworkAnswerChecker.lowConfidenceNote(language: .english))
    }

    @Test func requestFailureFallsBackToTheLowConfidenceNote() async {
        let client = FakeHomeworkCheckerInferenceClient(behavior: .fail)
        let checker = makeChecker(client)

        let result = await checker.check(problem: "x - 1 = 2", studentAnswer: "x = 3", language: .english)

        #expect(!result.isConfident)
        #expect(result.verdict == .notYet)
    }

    @Test func stripReasoningIsANoOpWithoutAThinkTag() {
        let text = #"{"correct_answer":"3","verdict":"correct","hint":"ok","confidence":"high"}"#
        #expect(HomeworkAnswerChecker.stripReasoning(text) == text)
    }

    @Test func japaneseCheckUsesTheJapaneseLowConfidenceNoteOnFailure() async {
        let client = FakeHomeworkCheckerInferenceClient(behavior: .fail)
        let checker = makeChecker(client)

        let result = await checker.check(problem: "x - 1 = 2", studentAnswer: "x = 3", language: .japanese)

        #expect(result.hint == HomeworkAnswerChecker.lowConfidenceNote(language: .japanese))
    }

    @Test func buildSystemPromptDiffersByLanguage() {
        let english = HomeworkAnswerChecker.buildSystemPrompt(language: .english)
        let japanese = HomeworkAnswerChecker.buildSystemPrompt(language: .japanese)
        #expect(english != japanese)
        #expect(!japanese.isEmpty)
    }

    @Test func buildUserPromptIncludesTheProblemAndAnswerInBothLanguages() {
        let english = HomeworkAnswerChecker.buildUserPrompt(problem: "x - 1 = 2", studentAnswer: "x = 3", language: .english)
        let japanese = HomeworkAnswerChecker.buildUserPrompt(problem: "x - 1 = 2", studentAnswer: "x = 3", language: .japanese)

        #expect(english.contains("x - 1 = 2") && english.contains("x = 3"))
        #expect(japanese.contains("x - 1 = 2") && japanese.contains("x = 3"))
        #expect(english != japanese)
    }
}
