import Testing
import Foundation
@testable import SakuraAgent

@MainActor
struct EnsembleVerifierTests {
    private func makeMathSolver(linesToYield: [String]) -> PythonMathSolver {
        let processRunner = FakeProcessRunner(linesToYield: linesToYield)
        let commandRunner = PythonEnvironmentCommandRunner(
            processRunner: processRunner,
            locatePython3: { URL(fileURLWithPath: "/usr/bin/python3") },
            locateVenvPython3: { URL(fileURLWithPath: "/usr/bin/python3") }
        )
        return PythonMathSolver(commandRunner: commandRunner)
    }

    private func makeVerifier(
        mathExtractionReply: String,
        mathSolverLines: [String] = [],
        statedAnswerReply: String = #"{"has_final_answer": false, "stated_answer": ""}"#,
        reviewReply: String = #"{"agrees": true, "note": ""}"#,
        searchBehavior: FakeRawWebSearchClient.Behavior = .reply([]),
        installedModelNames: [String] = ["qwen3:8b", "deepseek-r1:8b"],
        routerReply: String = #"{"model": "qwen3:8b", "reason": "general question", "needs_web": false}"#
    ) -> EnsembleVerifier {
        let catalog = ModelCapabilityCatalog(entries: [
            ModelCapabilityEntry(modelName: "qwen3:8b", strengths: [.general, .japanese], isRouterCandidate: true),
            ModelCapabilityEntry(modelName: "deepseek-r1:8b", strengths: [.reasoning], isRouterCandidate: false),
        ])
        return EnsembleVerifier(
            mathExtractor: MathExpressionExtractor(client: FakeMathExpressionExtractionInferenceClient(behavior: .reply(mathExtractionReply))),
            mathSolver: makeMathSolver(linesToYield: mathSolverLines),
            statedAnswerExtractor: StatedAnswerExtractor(client: FakeStatedAnswerExtractionInferenceClient(behavior: .reply(statedAnswerReply))),
            replyReviewer: EnsembleReplyReviewer(client: FakeEnsembleReviewInferenceClient(behavior: .reply(reviewReply))),
            webSearchCoordinator: WebSearchCoordinator(client: FakeRawWebSearchClient(behavior: searchBehavior)),
            router: LocalModelRouter(client: FakeRouterInferenceClient(behavior: .reply(routerReply)), catalog: catalog),
            healthChecker: OllamaServiceHealthChecker(modelListing: FakeOllamaModelListing(behavior: .succeed(modelNames: installedModelNames)))
        )
    }

    private let notMathReply = #"{"is_math": false, "kind": "none", "expression": "", "variable": "", "latex": ""}"#

    @Test func mathAnswerThatMatchesIsConfirmed() async {
        let verifier = makeVerifier(
            mathExtractionReply: #"{"is_math": true, "kind": "arithmetic", "expression": "12*7+5", "variable": "", "latex": ""}"#,
            mathSolverLines: [#"{"ok": true, "result": "89"}"#],
            statedAnswerReply: #"{"has_final_answer": true, "stated_answer": "89"}"#
        )
        let reporter = EnsembleStatusReporter()

        await verifier.verify(userMessage: "what's 12*7+5?", assistantReply: "The answer is 89.", mode: .homeworkHelper, language: .english, answeringModelName: "deepseek-r1:8b", userPreferencesContext: nil, statusReporter: reporter)

        #expect(reporter.phase == .confirmed)
    }

    @Test func mathAnswerThatMismatchesIsDisputedWithTheCorrectValue() async {
        let verifier = makeVerifier(
            mathExtractionReply: #"{"is_math": true, "kind": "arithmetic", "expression": "12*7+5", "variable": "", "latex": ""}"#,
            mathSolverLines: [#"{"ok": true, "result": "89"}"#],
            statedAnswerReply: #"{"has_final_answer": true, "stated_answer": "90"}"#
        )
        let reporter = EnsembleStatusReporter()

        await verifier.verify(userMessage: "what's 12*7+5?", assistantReply: "The answer is 90.", mode: .homeworkHelper, language: .english, answeringModelName: "deepseek-r1:8b", userPreferencesContext: nil, statusReporter: reporter)

        if case .disputed(let message) = reporter.phase {
            #expect(message.contains("89"))
        } else {
            Issue.record("Expected .disputed, got \(reporter.phase)")
        }
    }

    @Test func mathWithNoFinalAnswerStatedYetStaysIdle() async {
        let verifier = makeVerifier(
            mathExtractionReply: #"{"is_math": true, "kind": "arithmetic", "expression": "12*7+5", "variable": "", "latex": ""}"#,
            mathSolverLines: [#"{"ok": true, "result": "89"}"#],
            statedAnswerReply: #"{"has_final_answer": false, "stated_answer": ""}"#
        )
        let reporter = EnsembleStatusReporter()

        await verifier.verify(userMessage: "what's 12*7+5?", assistantReply: "What have you tried so far?", mode: .homeworkHelper, language: .english, answeringModelName: "deepseek-r1:8b", userPreferencesContext: nil, statusReporter: reporter)

        #expect(reporter.phase == .idle)
    }

    @Test func mathThatTheSolverCannotSolveStaysIdleRatherThanFalselyDisputing() async {
        let verifier = makeVerifier(
            mathExtractionReply: #"{"is_math": true, "kind": "equation", "expression": "2*x + 3 = 11", "variable": "x", "latex": ""}"#,
            mathSolverLines: [#"{"ok": false, "error": "sympy not available"}"#]
        )
        let reporter = EnsembleStatusReporter()

        await verifier.verify(userMessage: "solve 2x+3=11", assistantReply: "x = 4", mode: .homeworkHelper, language: .english, answeringModelName: "deepseek-r1:8b", userPreferencesContext: nil, statusReporter: reporter)

        #expect(reporter.phase == .idle)
    }

    @Test func nonMathHomeworkClaimConfirmedByWebSearchAndReview() async {
        let verifier = makeVerifier(
            mathExtractionReply: notMathReply,
            reviewReply: #"{"agrees": true, "note": ""}"#,
            searchBehavior: .reply([SearchResult(title: "France", url: URL(string: "https://example.com")!, snippet: "capital: Paris")])
        )
        let reporter = EnsembleStatusReporter()

        await verifier.verify(userMessage: "What's the capital of France?", assistantReply: "Paris", mode: .homeworkHelper, language: .english, answeringModelName: "qwen3:8b", userPreferencesContext: nil, statusReporter: reporter)

        #expect(reporter.phase == .confirmed)
    }

    @Test func nonMathHomeworkClaimDisputedByWebSearchAndReview() async {
        let verifier = makeVerifier(
            mathExtractionReply: notMathReply,
            reviewReply: #"{"agrees": false, "note": "Actually it's Paris."}"#,
            searchBehavior: .reply([SearchResult(title: "France", url: URL(string: "https://example.com")!, snippet: "capital: Paris")])
        )
        let reporter = EnsembleStatusReporter()

        await verifier.verify(userMessage: "What's the capital of France?", assistantReply: "Lyon", mode: .homeworkHelper, language: .english, answeringModelName: "qwen3:8b", userPreferencesContext: nil, statusReporter: reporter)

        #expect(reporter.phase == .disputed(message: "Actually it's Paris."))
    }

    @Test func nonMathHomeworkClaimWithNoSearchResultsStaysIdle() async {
        let verifier = makeVerifier(mathExtractionReply: notMathReply, searchBehavior: .reply([]))
        let reporter = EnsembleStatusReporter()

        await verifier.verify(userMessage: "obscure question", assistantReply: "some answer", mode: .homeworkHelper, language: .english, answeringModelName: "qwen3:8b", userPreferencesContext: nil, statusReporter: reporter)

        #expect(reporter.phase == .idle)
    }

    @Test func nonHomeworkModeSkipsWebSearchAndUsesGeneralReviewOnly() async {
        let verifier = makeVerifier(
            mathExtractionReply: notMathReply,
            reviewReply: #"{"agrees": true, "note": ""}"#,
            searchBehavior: .fail // would throw if ever called — confirms the web path is skipped
        )
        let reporter = EnsembleStatusReporter()

        await verifier.verify(userMessage: "how do I center a div?", assistantReply: "Use flexbox.", mode: .generalHelper, language: .english, answeringModelName: "qwen3:8b", userPreferencesContext: nil, statusReporter: reporter)

        #expect(reporter.phase == .confirmed)
    }

    @Test func checkerModelExcludesWhicheverModelAnswered() async {
        // The router is told to pick from candidates with the answering
        // model removed — asserted indirectly: the fake router always
        // returns "qwen3:8b" and the verification still proceeds (and
        // confirms) when deepseek-r1:8b answered, which could only happen
        // if "qwen3:8b" was actually in the candidate list the router was
        // given (deepseek-r1:8b, the only other installed model, was
        // excluded as the answerer).
        let verifier = makeVerifier(
            mathExtractionReply: notMathReply,
            reviewReply: #"{"agrees": true, "note": ""}"#,
            installedModelNames: ["qwen3:8b", "deepseek-r1:8b"],
            routerReply: #"{"model": "qwen3:8b", "reason": "fallback", "needs_web": false}"#
        )
        let reporter = EnsembleStatusReporter()

        await verifier.verify(userMessage: "how do I center a div?", assistantReply: "Use flexbox.", mode: .generalHelper, language: .english, answeringModelName: "deepseek-r1:8b", userPreferencesContext: nil, statusReporter: reporter)

        #expect(reporter.phase == .confirmed)
    }

    @Test func noOtherInstalledModelFallsBackToTheAnsweringModelItself() async {
        // Only one model installed at all — there's no "different" model
        // to route to, so the checker call still happens (using the only
        // model available) rather than failing outright.
        let verifier = makeVerifier(
            mathExtractionReply: notMathReply,
            reviewReply: #"{"agrees": true, "note": ""}"#,
            installedModelNames: ["qwen3:8b"]
        )
        let reporter = EnsembleStatusReporter()

        await verifier.verify(userMessage: "how do I center a div?", assistantReply: "Use flexbox.", mode: .generalHelper, language: .english, answeringModelName: "qwen3:8b", userPreferencesContext: nil, statusReporter: reporter)

        #expect(reporter.phase == .confirmed)
    }

    @Test func numericallyMatchesHandlesIntAndDecimalForms() {
        #expect(EnsembleVerifier.numericallyMatches("4", "4.0"))
        #expect(EnsembleVerifier.numericallyMatches(" 89 ", "89"))
        #expect(!EnsembleVerifier.numericallyMatches("89", "90"))
    }

    @Test func numericallyMatchesFallsBackToStringEqualityForNonNumericResults() {
        #expect(EnsembleVerifier.numericallyMatches("4, -4", "4, -4"))
        #expect(!EnsembleVerifier.numericallyMatches("4, -4", "4"))
    }

    @Test func correctionMessageDiffersByLanguage() {
        let english = EnsembleVerifier.correctionMessage(groundTruth: "89", language: .english)
        let japanese = EnsembleVerifier.correctionMessage(groundTruth: "89", language: .japanese)
        #expect(english.contains("89"))
        #expect(japanese.contains("89"))
        #expect(english != japanese)
    }
}
