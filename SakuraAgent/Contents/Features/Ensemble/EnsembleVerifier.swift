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
/// The checker model is picked by the same auto router every normal answer
/// goes through (`LocalModelRouter`), with whichever model just answered
/// excluded from the candidate list it's told about — so the router can
/// never recommend the same model twice, and its own strength-matching
/// naturally lands on a model in the same suitability class (for example,
/// a reasoning-heavy question that answered via `deepseek-r1:8b` reroutes
/// to the next-best reasoning/general match among the *other* installed
/// models, falling back to the mode's default — in practice, "qwen" — when
/// no closer match is installed).
nonisolated struct EnsembleVerifier {
    private let mathExtractor: MathExpressionExtractor
    private let mathSolver: PythonMathSolver
    private let statedAnswerExtractor: StatedAnswerExtractor
    private let replyReviewer: EnsembleReplyReviewer
    private let webSearchCoordinator: WebSearchCoordinator
    private let searchResultSanitizer: SearchResultSanitizer
    private let router: LocalModelRouter
    private let healthChecker: OllamaServiceHealthChecker

    init(
        mathExtractor: MathExpressionExtractor = MathExpressionExtractor(),
        mathSolver: PythonMathSolver = PythonMathSolver(commandRunner: PythonEnvironmentCommandRunner(processRunner: FoundationProcessRunner())),
        statedAnswerExtractor: StatedAnswerExtractor = StatedAnswerExtractor(),
        replyReviewer: EnsembleReplyReviewer = EnsembleReplyReviewer(),
        webSearchCoordinator: WebSearchCoordinator = WebSearchCoordinator(client: SearxngRawWebSearchClient(transport: UnixSocketHTTPTransport(socketPath: SearxngPaths().socketURL.path), engines: WebSearchSettingsStore().selectedEngines)),
        searchResultSanitizer: SearchResultSanitizer = SearchResultSanitizer(),
        router: LocalModelRouter = LocalModelRouter(catalog: (try? ModelCapabilityCatalogLoader.load()) ?? ModelCapabilityCatalog(entries: []), modelLister: OllamaInstalledModelLister()),
        healthChecker: OllamaServiceHealthChecker = OllamaServiceHealthChecker()
    ) {
        self.mathExtractor = mathExtractor
        self.mathSolver = mathSolver
        self.statedAnswerExtractor = statedAnswerExtractor
        self.replyReviewer = replyReviewer
        self.webSearchCoordinator = webSearchCoordinator
        self.searchResultSanitizer = searchResultSanitizer
        self.router = router
        self.healthChecker = healthChecker
    }

    @MainActor
    func verify(
        userMessage: String,
        assistantReply: String,
        mode: AssistantMode,
        language: SupportedLanguage,
        answeringModelName: String?,
        userPreferencesContext: String?,
        statusReporter: EnsembleStatusReporter
    ) async {
        statusReporter.reportThinking()
        let checkerModelName = await resolveCheckerModelName(userMessage: userMessage, mode: mode, language: language, answeringModelName: answeringModelName)

        if let mathExtraction = await mathExtractor.extract(problemText: userMessage, language: language),
           mathExtraction.isMath, mathExtraction.kind != .notMath {
            // Math correctness never depends on who the user is, so the
            // deterministic ground-truth check skips this context
            // entirely — only the two model-opinion paths below need it.
            await verifyMath(mathExtraction, assistantReply: assistantReply, language: language, checkerModelName: checkerModelName, statusReporter: statusReporter)
            return
        }

        if mode == .homeworkHelper {
            await verifyWithWebSearch(userMessage: userMessage, assistantReply: assistantReply, language: language, checkerModelName: checkerModelName, userPreferencesContext: userPreferencesContext, statusReporter: statusReporter)
            return
        }

        await verifyGenerally(userMessage: userMessage, assistantReply: assistantReply, language: language, checkerModelName: checkerModelName, userPreferencesContext: userPreferencesContext, statusReporter: statusReporter)
    }

    /// Sends the same question to `LocalModelRouter` every normal answer
    /// goes through, but with `answeringModelName` removed from the
    /// candidate list it's told about — the router's own
    /// `installedModelNames.contains(reply.model)` guard then can never
    /// land back on the model that already answered. Never consults
    /// `ManualModelOverrideStore`'s pin — that pin is about who answers,
    /// not who double-checks, and honoring it here would defeat the
    /// "different model" requirement whenever the user has one pinned.
    private func resolveCheckerModelName(userMessage: String, mode: AssistantMode, language: SupportedLanguage, answeringModelName: String?) async -> String {
        let installedModelNames: [String]
        if case .reachable(let names) = await healthChecker.checkHealth() {
            installedModelNames = names
        } else {
            installedModelNames = []
        }
        let candidateNames = installedModelNames.filter { $0 != answeringModelName }
        guard !candidateNames.isEmpty else { return answeringModelName ?? mode.defaultModelName }

        let decision = await router.route(
            question: userMessage,
            mode: mode.rawValue,
            language: language.rawValue,
            installedModelNames: candidateNames,
            fallbackModelName: mode.defaultModelName
        )
        return decision.modelName
    }

    @MainActor
    private func verifyMath(
        _ mathExtraction: MathExpressionExtraction,
        assistantReply: String,
        language: SupportedLanguage,
        checkerModelName: String,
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
        guard let stated = await statedAnswerExtractor.extract(assistantReply: assistantReply, language: language, modelName: checkerModelName), stated.hasFinalAnswer else {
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
        checkerModelName: String,
        userPreferencesContext: String?,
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
        guard let review = await replyReviewer.review(question: userMessage, reply: assistantReply, evidence: evidence, language: language, modelName: checkerModelName, userPreferencesContext: userPreferencesContext) else {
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
        checkerModelName: String,
        userPreferencesContext: String?,
        statusReporter: EnsembleStatusReporter
    ) async {
        statusReporter.reportVerifyingWithSecondModel()
        guard let review = await replyReviewer.review(question: userMessage, reply: assistantReply, evidence: nil, language: language, modelName: checkerModelName, userPreferencesContext: userPreferencesContext) else {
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
