import Foundation

/// What the checker found, with the privately-computed correct answer
/// already stripped out — it exists only inside `HomeworkAnswerChecker`
/// long enough to run the guardrail check, never on this type (plan:
/// "works out the correct answer privately (not shown)").
nonisolated struct HomeworkCheckResult: Equatable, Sendable {
    nonisolated enum Verdict: Equatable, Sendable {
        case correct
        case notYet
    }

    let verdict: Verdict
    let hint: String
    /// `false` means the checker itself wasn't confident — plan: "show an
    /// 'I'm not fully sure, double-check with your textbook or teacher'
    /// note when the checker's confidence is low." Showing that note is a
    /// UI concern (Phase 8); `lowConfidenceNote(language:)` below is ready
    /// for it.
    let isConfident: Bool
}

/// Raw shape of the checker model's JSON reply. `correctAnswer` is read
/// only to run the guardrail check against `hint` — it's discarded before
/// `HomeworkCheckResult` is constructed.
private struct HomeworkCheckReply: Decodable {
    let correctAnswer: String
    let verdict: String
    let hint: String
    let confidence: String

    enum CodingKeys: String, CodingKey {
        case correctAnswer = "correct_answer"
        case verdict, hint, confidence
    }
}

/// Narrow seam for "ask a model to privately check a homework answer, get
/// back raw text" so `HomeworkAnswerChecker` is testable without a real
/// Ollama server.
nonisolated protocol HomeworkCheckerInferenceClient: Sendable {
    func checkAnswer(systemPrompt: String, userPrompt: String, modelName: String, numCtx: Int) async throws -> String
}

/// Works out whether a student's answer is correct without ever revealing
/// the correct answer itself: asks the model to privately solve the
/// problem and compare, then runs the hint through `HomeworkGuardrailFilter`
/// before returning (plan: "`HomeworkAnswerChecker` works out the correct
/// answer privately... returns only 'correct' or 'not yet', plus a hint").
/// Has no web-search dependency at all — "the answer checker never
/// searches" is true by construction, not by a setting that could be
/// toggled on.
nonisolated struct HomeworkAnswerChecker {
    private let client: any HomeworkCheckerInferenceClient
    private let guardrail: HomeworkGuardrailFilter
    private let modelName: String
    private let numCtx: Int
    private let mathExtractor: MathExpressionExtractor
    private let mathSolver: PythonMathSolver

    /// `deepseek-r1:8b` per the plan and Phase 2's `ModelCapabilityCatalog`
    /// role table ("Step-by-step reasoning: math and logic, Homework
    /// answer checker").
    init(
        client: any HomeworkCheckerInferenceClient = OllamaHomeworkCheckerInferenceClient(),
        guardrail: HomeworkGuardrailFilter = HomeworkGuardrailFilter(),
        modelName: String = "deepseek-r1:8b",
        numCtx: Int = 4096,
        mathExtractor: MathExpressionExtractor = MathExpressionExtractor(),
        mathSolver: PythonMathSolver = PythonMathSolver(commandRunner: PythonEnvironmentCommandRunner(processRunner: FoundationProcessRunner()))
    ) {
        self.client = client
        self.guardrail = guardrail
        self.modelName = modelName
        self.numCtx = numCtx
        self.mathExtractor = mathExtractor
        self.mathSolver = mathSolver
    }

    /// Math problems are checked deterministically (`MathExpressionExtractor`
    /// + `PythonMathSolver`, never an LLM's own arithmetic); everything
    /// else falls back to the original private-LLM-check path. A math
    /// problem the solver can't actually solve (missing `sympy`, a parse
    /// failure) also falls back to the LLM path, rather than reporting an
    /// unconfident "not yet" for something that was never actually checked.
    func check(problem: String, studentAnswer: String, language: SupportedLanguage) async -> HomeworkCheckResult {
        if let mathResult = await checkMathDeterministically(problem: problem, studentAnswer: studentAnswer, language: language) {
            return mathResult
        }

        let systemPrompt = Self.buildSystemPrompt(language: language)
        let userPrompt = Self.buildUserPrompt(problem: problem, studentAnswer: studentAnswer, language: language)

        guard
            let raw = try? await client.checkAnswer(systemPrompt: systemPrompt, userPrompt: userPrompt, modelName: modelName, numCtx: numCtx),
            let data = Self.stripReasoning(raw).data(using: .utf8),
            let reply = try? JSONDecoder().decode(HomeworkCheckReply.self, from: data)
        else {
            return Self.lowConfidenceFallback(language: language)
        }

        let verdict: HomeworkCheckResult.Verdict = reply.verdict == "correct" ? .correct : .notYet
        // A correct answer gets the praise message; the model's hint is only for "not yet".
        let safeHint = verdict == .correct
            ? Self.correctHint(language: language)
            : guardrail.filterHint(reply.hint, correctAnswer: reply.correctAnswer, language: language)
        return HomeworkCheckResult(verdict: verdict, hint: safeHint, isConfident: reply.confidence == "high")
    }

    /// Long division with one or more digits replaced by `X`
    /// (`EquationTextSerializer`'s "figure out what digit each X stands
    /// for" phrasing) is exactly the kind of input `PythonMathSolver`
    /// can't parse as a number — `math_solver.py` reports an error, which
    /// `PythonMathSolver.solve` turns into `.failed(reason:)`, which makes
    /// this whole function return `nil` here, same as any other math the
    /// deterministic solver can't handle. `check(problem:studentAnswer:language:)`
    /// then falls through to the general LLM path below, which is the one
    /// actually equipped to reason through a digit puzzle like this.
    private func checkMathDeterministically(problem: String, studentAnswer: String, language: SupportedLanguage) async -> HomeworkCheckResult? {
        guard
            let extraction = await mathExtractor.extract(problemText: problem, language: language),
            extraction.isMath, extraction.kind != .notMath
        else { return nil }

        let outcome = await mathSolver.solve(kind: extraction.kind.rawValue, expression: extraction.expression, variable: extraction.variable)
        guard case .solved(let groundTruth) = outcome else { return nil }

        let matches = EnsembleVerifier.numericallyMatches(studentAnswer, groundTruth)
        guard !matches else {
            return HomeworkCheckResult(verdict: .correct, hint: Self.correctHint(language: language), isConfident: true)
        }
        let hint = await teachingHint(problem: problem, studentAnswer: studentAnswer, groundTruth: groundTruth, language: language)
        return HomeworkCheckResult(verdict: .notYet, hint: hint, isConfident: true)
    }

    /// The exact answer (`groundTruth`) is already known deterministically
    /// — this call exists only to get a real, worked explanation of the
    /// *method* in place of the generic `notYetHint` fallback, not to
    /// verify anything again. Reuses `check`'s own
    /// correct_answer/verdict/hint/confidence JSON shape (only `hint` is
    /// read here) rather than a second client/schema. Never blocks the
    /// deterministic path on an LLM round-trip failing: falls back to
    /// `notYetHint` if the call fails, decodes to nothing, or the
    /// guardrail filter — checked against the real `groundTruth`, same as
    /// every hint this type returns — catches a leak.
    private func teachingHint(problem: String, studentAnswer: String, groundTruth: String, language: SupportedLanguage) async -> String {
        let systemPrompt = Self.buildTeachingSystemPrompt(language: language)
        let userPrompt = Self.buildUserPrompt(problem: problem, studentAnswer: studentAnswer, language: language)
        guard
            let raw = try? await client.checkAnswer(systemPrompt: systemPrompt, userPrompt: userPrompt, modelName: modelName, numCtx: numCtx),
            let data = Self.stripReasoning(raw).data(using: .utf8),
            let reply = try? JSONDecoder().decode(HomeworkCheckReply.self, from: data),
            !reply.hint.isEmpty
        else {
            return Self.notYetHint(language: language)
        }
        return guardrail.filterHint(reply.hint, correctAnswer: groundTruth, language: language)
    }

    static func buildTeachingSystemPrompt(language: SupportedLanguage) -> String {
        switch language {
        case .english:
            return """
            A student's homework answer has already been determined to be incorrect by an exact \
            calculation — you do not need to verify it again. Reply with JSON only: \
            {"correct_answer": "", "verdict": "not_yet", \
            "hint": "<a step-by-step explanation of the correct method for solving this type of \
            problem — where her reasoning likely went wrong and what to do instead — written so \
            it does not state or spell out the final numeric answer>", "confidence": "high"}.
            """
        case .japanese:
            return """
            生徒の宿題の答えは、正確な計算によってすでに誤りだと判定されています。もう一度確認する\
            必要はありません。JSONのみで返答してください: {"correct_answer": "", \
            "verdict": "not_yet", "hint": "<この種の問題を正しく解く方法の段階的な説明。彼女の考\
            え方のどこが間違っていたか、代わりに何をすべきかを含め、最終的な数値の答えを述べたり書\
            き出したりしないように書くこと>", "confidence": "high"}.
            """
        }
    }

    /// The ways a correct answer is confirmed and praised; one is picked at random.
    static func correctPraises(language: SupportedLanguage) -> [String] {
        switch language {
        case .english:
            return ["That's correct! Great job!", "Correct — awesome work!", "Yes, that's right! Fantastic job!", "That's correct! You nailed it!"]
        case .japanese:
            return ["正解です！よくできました！", "正解！すごいね！", "その通り！とてもよくできました！", "正解です！やったね、さすが！"]
        }
    }

    static func correctHint(language: SupportedLanguage) -> String {
        correctPraises(language: language).randomElement() ?? correctPraises(language: language)[0]
    }

    static func notYetHint(language: SupportedLanguage) -> String {
        switch language {
        case .english: return "Not quite yet — try working through it again."
        case .japanese: return "まだ違います — もう一度やってみてください。"
        }
    }

    /// `deepseek-r1` wraps its chain of thought in `<think>...</think>`
    /// before the actual reply; only what follows is the JSON this type
    /// decodes (plan: "strip its reasoning output so only the verdict and
    /// hint are shown"). No-op if there's no closing tag.
    static func stripReasoning(_ raw: String) -> String {
        guard let thinkEnd = raw.range(of: "</think>") else { return raw }
        return String(raw[thinkEnd.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func lowConfidenceFallback(language: SupportedLanguage) -> HomeworkCheckResult {
        HomeworkCheckResult(verdict: .notYet, hint: lowConfidenceNote(language: language), isConfident: false)
    }

    static func lowConfidenceNote(language: SupportedLanguage) -> String {
        switch language {
        case .english: return "I'm not fully sure — please double-check with your textbook or teacher."
        case .japanese: return "はっきりとは分かりません — 教科書や先生にも確認してください。"
        }
    }

    static func buildSystemPrompt(language: SupportedLanguage) -> String {
        switch language {
        case .english:
            return """
            You are privately checking a student's homework answer. Work out the correct answer \
            yourself, then compare it with her answer. This may be a missing-digit puzzle (e.g. \
            a long division problem with some digits replaced by "X") rather than an ordinary \
            problem with one numeric answer — if so, your own worked answer is the full set of \
            digit values. Reply with JSON only: \
            {"correct_answer": "<your own worked answer, never shown to the student>", \
            "verdict": "correct" or "not_yet", \
            "hint": "<if not_yet, a step-by-step explanation of the correct method — where her \
            reasoning went wrong and what to do instead, not just a pointer — written so it \
            does not state or spell out the correct answer>", "confidence": "high" or "low"}.
            """
        case .japanese:
            return """
            あなたは生徒の宿題の答えを内密に確認しています。まず自分で正しい答えを導き出し、\
            それから彼女の答えと比較してください。これは数字の一部が「X」に置き換えられた、答えが\
            一つの数値ではないパズル(一部の桁がXになった筆算の割り算など)である場合もあります。\
            その場合、自分で導いた答えはすべての桁の値の組み合わせになります。JSONのみで返答して\
            ください: \
            {"correct_answer": "<自分で導いた答え。生徒には決して見せない>", \
            "verdict": "correct" または "not_yet", \
            "hint": "<not_yetの場合、正しい方法の段階的な説明。彼女の考え方のどこが間違っていたか\
            と代わりに何をすべきかを含め、単なる指摘ではなく、正しい答えを述べたり書き出したりしな\
            いように書くこと>", "confidence": "high" または "low"}.
            """
        }
    }

    static func buildUserPrompt(problem: String, studentAnswer: String, language: SupportedLanguage) -> String {
        switch language {
        case .english: return "Problem: \(problem)\nStudent's answer: \(studentAnswer)"
        case .japanese: return "問題: \(problem)\n生徒の答え: \(studentAnswer)"
        }
    }
}
