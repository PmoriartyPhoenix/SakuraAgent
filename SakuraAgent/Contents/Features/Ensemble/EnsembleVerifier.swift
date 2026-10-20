import Foundation

/// The second-model check itself, run strictly after the primary model's
/// turn has already finished and been shown (see
/// `Docs/Decisions/Phase12-Ensemble-Verification.md` for why — ManifoldKit
/// streams live with no pre-display hook, and there's no public API to
/// inject or patch a chat message after the fact either). Every step here
/// runs sequentially, one `await` at a time — this Mac can't hold two
/// Ollama models resident together, so nothing here ever runs concurrently
/// with the primary model's own generation or with another Ensemble step.
///
/// Math gets a deterministic check (extract → `PythonMathSolver`, never an
/// LLM's own arithmetic). Everything else gets a second model's opinion —
/// Homework Helper's non-math claims are given web search evidence first;
/// every other mode's reply is reviewed without it, since only Homework
/// Helper's plan calls for fact-checking against the web.
///
/// Uses `deepseek-r1:8b` for every second-model call here, matching
/// `HomeworkAnswerChecker`'s own already-established choice of checker
/// model — picking a model guaranteed to differ from whatever answered
/// would need threading the answering model's name through this whole
/// pipeline for a benefit this app's single-Mac, one-model-at-a-time
/// reality doesn't need: the checker model is always reloaded fresh here
/// regardless, so "a different model" and "deepseek-r1:8b specifically"
/// come to the same thing in practice.
nonisolated struct EnsembleVerifier {
    private let mathExtractor: MathExpressionExtractor
    private let mathSolver: PythonMathSolver
    private let statedAnswerExtractor: StatedAnswerExtractor
    private let replyReviewer: EnsembleReplyReviewer
    private let webSearchCoordinator: WebSearchCoordinator
    private let searchResultSanitizer: SearchResultSanitizer

    init(
        mathExtractor: MathExpressionExtractor = MathExpressionExtractor(),
        mathSolver: PythonMathSolver = PythonMathSolver(commandRunner: PythonEnvironmentCommandRunner(processRunner: FoundationProcessRunner())),
        statedAnswerExtractor: StatedAnswerExtractor = StatedAnswerExtractor(),
        replyReviewer: EnsembleReplyReviewer = EnsembleReplyReviewer(),
        webSearchCoordinator: WebSearchCoordinator = WebSearchCoordinator(client: SearxngRawWebSearchClient(baseURL: WebSearchSettingsStore().searxngBaseURL)),
        searchResultSanitizer: SearchResultSanitizer = SearchResultSanitizer()
    ) {
        self.mathExtractor = mathExtractor
        self.mathSolver = mathSolver
        self.statedAnswerExtractor = statedAnswerExtractor
        self.replyReviewer = replyReviewer
        self.webSearchCoordinator = webSearchCoordinator
        self.searchResultSanitizer = searchResultSanitizer
    }

    @MainActor
    func verify(
        userMessage: String,
        assistantReply: String,
        mode: AssistantMode,
        language: SupportedLanguage,
        statusReporter: EnsembleStatusReporter
    ) async {
        statusReporter.reportThinking()

        if let mathExtraction = await mathExtractor.extract(problemText: userMessage, language: language),
           mathExtraction.isMath, mathExtraction.kind != .notMath {
            await verifyMath(mathExtraction, assistantReply: assistantReply, language: language, statusReporter: statusReporter)
            return
        }

        if mode == .homeworkHelper {
            await verifyWithWebSearch(userMessage: userMessage, assistantReply: assistantReply, language: language, statusReporter: statusReporter)
            return
        }

        await verifyGenerally(userMessage: userMessage, assistantReply: assistantReply, language: language, statusReporter: statusReporter)
    }

    @MainActor
    private func verifyMath(
        _ mathExtraction: MathExpressionExtraction,
        assistantReply: String,
        language: SupportedLanguage,
        statusReporter: EnsembleStatusReporter
    ) async {
        statusReporter.reportCheckingMath()
        let solverOutcome = await mathSolver.solve(kind: mathExtraction.kind.rawValue, expression: mathExtraction.expression, variable: mathExtraction.variable)
        guard case .solved(let groundTruth) = solverOutcome else {
            // No ground truth to compare against (sympy missing, parse
            // failure, timeout) — stay silent rather than falsely
            // confirming or disputing something we couldn't actually check.
            statusReporter.reset()
            return
        }

        statusReporter.reportVerifyingWithSecondModel()
        guard let stated = await statedAnswerExtractor.extract(assistantReply: assistantReply, language: language), stated.hasFinalAnswer else {
            // Still teaching — nothing stated yet to check.
            statusReporter.reset()
            return
        }

        if Self.numericallyMatches(stated.statedAnswer, groundTruth) {
            statusReporter.reportConfirmed()
        } else {
            statusReporter.reportDisputed(message: Self.correctionMessage(groundTruth: groundTruth, language: language))
        }
    }

    @MainActor
    private func verifyWithWebSearch(
        userMessage: String,
        assistantReply: String,
        language: SupportedLanguage,
        statusReporter: EnsembleStatusReporter
    ) async {
        statusReporter.reportSearchingWeb(query: userMessage)
        await webSearchCoordinator.beginNewRound()
        guard let rawResults = try? await webSearchCoordinator.search(query: userMessage, maxResults: 3) else {
            statusReporter.reset()
            return
        }
        let results = searchResultSanitizer.sanitize(rawResults)
        guard !results.isEmpty else {
            statusReporter.reset()
            return
        }
        let evidence = results.map { "\($0.title): \($0.snippet)" }.joined(separator: "\n")

        statusReporter.reportVerifyingWithSecondModel()
        guard let review = await replyReviewer.review(question: userMessage, reply: assistantReply, evidence: evidence, language: language) else {
            statusReporter.reset()
            return
        }
        if review.agrees {
            statusReporter.reportConfirmed()
        } else {
            statusReporter.reportDisputed(message: review.note)
        }
    }

    @MainActor
    private func verifyGenerally(
        userMessage: String,
        assistantReply: String,
        language: SupportedLanguage,
        statusReporter: EnsembleStatusReporter
    ) async {
        statusReporter.reportVerifyingWithSecondModel()
        guard let review = await replyReviewer.review(question: userMessage, reply: assistantReply, evidence: nil, language: language) else {
            statusReporter.reset()
            return
        }
        if review.agrees {
            statusReporter.reportConfirmed()
        } else {
            statusReporter.reportDisputed(message: review.note)
        }
    }

    /// Numeric comparison with a small tolerance when both sides parse as
    /// numbers (handles "4" vs "4.0", rounding); falls back to normalized
    /// string equality for symbolic/non-numeric results (e.g. sympy
    /// returning `"4, -4"` for multiple solutions).
    static func numericallyMatches(_ stated: String, _ groundTruth: String) -> Bool {
        let normalizedStated = stated.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedTruth = groundTruth.trimmingCharacters(in: .whitespacesAndNewlines)
        if let statedNumber = Double(normalizedStated), let truthNumber = Double(normalizedTruth) {
            return abs(statedNumber - truthNumber) < 0.0001
        }
        return normalizedStated == normalizedTruth
    }

    static func correctionMessage(groundTruth: String, language: SupportedLanguage) -> String {
        switch language {
        case .english:
            return "Double-check that — working it out gives \(groundTruth)."
        case .japanese:
            return "もう一度確認してください — 計算すると \(groundTruth) になります。"
        }
    }
}
