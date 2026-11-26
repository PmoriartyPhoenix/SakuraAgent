import Testing
import Foundation
@testable import SakuraAgent

struct HomeworkAnswerCheckerMathTests {
    private func makeChecker(
        mathExtractionReply: String,
        mathSolverLines: [String],
        llmClient: FakeHomeworkCheckerInferenceClient = FakeHomeworkCheckerInferenceClient(behavior: .fail)
    ) -> HomeworkAnswerChecker {
        let mathExtractor = MathExpressionExtractor(client: FakeMathExpressionExtractionInferenceClient(behavior: .reply(mathExtractionReply)))
        let processRunner = FakeProcessRunner(linesToYield: mathSolverLines)
        let commandRunner = PythonEnvironmentCommandRunner(processRunner: processRunner, locatePython3: { URL(fileURLWithPath: "/usr/bin/python3") }, locateVenvPython3: { URL(fileURLWithPath: "/usr/bin/python3") })
        let mathSolver = PythonMathSolver(commandRunner: commandRunner)
        return HomeworkAnswerChecker(client: llmClient, mathExtractor: mathExtractor, mathSolver: mathSolver)
    }

    @Test func correctMathAnswerIsConfirmedWithoutAskingTheLLM() async {
        let checker = makeChecker(
            mathExtractionReply: #"{"is_math": true, "kind": "arithmetic", "expression": "12*7+5", "variable": "", "latex": ""}"#,
            mathSolverLines: [#"{"ok": true, "result": "89"}"#]
        )

        let result = await checker.check(problem: "what's 12*7+5?", studentAnswer: "89", language: .english)

        #expect(result.verdict == .correct)
        #expect(result.isConfident)
    }

    @Test func wrongMathAnswerIsNotYetWithoutRevealingTheCorrectValue() async {
        let checker = makeChecker(
            mathExtractionReply: #"{"is_math": true, "kind": "arithmetic", "expression": "12*7+5", "variable": "", "latex": ""}"#,
            mathSolverLines: [#"{"ok": true, "result": "89"}"#]
        )

        let result = await checker.check(problem: "what's 12*7+5?", studentAnswer: "90", language: .english)

        #expect(result.verdict == .notYet)
        #expect(!result.hint.contains("89"))
    }

    @Test func equationSolvedViaSympyIsCheckedDeterministically() async {
        let checker = makeChecker(
            mathExtractionReply: #"{"is_math": true, "kind": "equation", "expression": "2*x + 3 = 11", "variable": "x", "latex": ""}"#,
            mathSolverLines: [#"{"ok": true, "result": "4"}"#]
        )

        let result = await checker.check(problem: "solve 2x + 3 = 11", studentAnswer: "4", language: .english)

        #expect(result.verdict == .correct)
    }

    @Test func nonMathProblemFallsBackToTheLLMPath() async {
        let llmClient = FakeHomeworkCheckerInferenceClient(behavior: .reply(#"{"correct_answer":"Paris","verdict":"correct","hint":"Good.","confidence":"high"}"#))
        let checker = makeChecker(
            mathExtractionReply: #"{"is_math": false, "kind": "none", "expression": "", "variable": "", "latex": ""}"#,
            mathSolverLines: [],
            llmClient: llmClient
        )

        let result = await checker.check(problem: "What's the capital of France?", studentAnswer: "Paris", language: .english)

        #expect(result.verdict == .correct)
    }

    @Test func wrongMathAnswerGetsARealTeachingHintFromTheModel() async {
        let llmClient = FakeHomeworkCheckerInferenceClient(behavior: .reply(
            #"{"correct_answer": "", "verdict": "not_yet", "hint": "Remember order of operations: multiply before you add.", "confidence": "high"}"#
        ))
        let checker = makeChecker(
            mathExtractionReply: #"{"is_math": true, "kind": "arithmetic", "expression": "12*7+5", "variable": "", "latex": ""}"#,
            mathSolverLines: [#"{"ok": true, "result": "89"}"#],
            llmClient: llmClient
        )

        let result = await checker.check(problem: "what's 12*7+5?", studentAnswer: "90", language: .english)

        #expect(result.verdict == .notYet)
        #expect(result.hint == "Remember order of operations: multiply before you add.")
        #expect(!result.hint.contains("89"))
    }

    @Test func teachingHintStillGuardsAgainstALeakedAnswer() async {
        let llmClient = FakeHomeworkCheckerInferenceClient(behavior: .reply(
            #"{"correct_answer": "", "verdict": "not_yet", "hint": "The answer is 89, you forgot to add 5.", "confidence": "high"}"#
        ))
        let checker = makeChecker(
            mathExtractionReply: #"{"is_math": true, "kind": "arithmetic", "expression": "12*7+5", "variable": "", "latex": ""}"#,
            mathSolverLines: [#"{"ok": true, "result": "89"}"#],
            llmClient: llmClient
        )

        let result = await checker.check(problem: "what's 12*7+5?", studentAnswer: "90", language: .english)

        #expect(!result.hint.contains("89"))
    }

    @Test func mathTheSolverCannotSolveFallsBackToTheLLMPath() async {
        let llmClient = FakeHomeworkCheckerInferenceClient(behavior: .reply(#"{"correct_answer":"4","verdict":"correct","hint":"Good.","confidence":"low"}"#))
        let checker = makeChecker(
            mathExtractionReply: #"{"is_math": true, "kind": "equation", "expression": "2*x + 3 = 11", "variable": "x", "latex": ""}"#,
            mathSolverLines: [#"{"ok": false, "error": "sympy not available"}"#],
            llmClient: llmClient
        )

        let result = await checker.check(problem: "solve 2x + 3 = 11", studentAnswer: "4", language: .english)

        #expect(result.verdict == .correct)
        #expect(!result.isConfident)
    }
}
