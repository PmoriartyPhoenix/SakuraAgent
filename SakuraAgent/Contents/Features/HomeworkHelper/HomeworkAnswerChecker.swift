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

    /// `deepseek-r1:8b` per the plan and Phase 2's `ModelCapabilityCatalog`
    /// role table ("Step-by-step reasoning: math and logic, Homework
    /// answer checker").
    init(
        client: any HomeworkCheckerInferenceClient = OllamaHomeworkCheckerInferenceClient(),
        guardrail: HomeworkGuardrailFilter = HomeworkGuardrailFilter(),
        modelName: String = "deepseek-r1:8b",
        numCtx: Int = 4096
    ) {
        self.client = client
        self.guardrail = guardrail
        self.modelName = modelName
        self.numCtx = numCtx
    }

    func check(problem: String, studentAnswer: String, language: SupportedLanguage) async -> HomeworkCheckResult {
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
        let safeHint = guardrail.filterHint(reply.hint, correctAnswer: reply.correctAnswer, language: language)
        return HomeworkCheckResult(verdict: verdict, hint: safeHint, isConfident: reply.confidence == "high")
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
            yourself, then compare it with her answer. Reply with JSON only: \
            {"correct_answer": "<your own worked answer, never shown to the student>", \
            "verdict": "correct" or "not_yet", \
            "hint": "<a short hint about where her reasoning went wrong, written so it does not \
            state or spell out the correct answer>", "confidence": "high" or "low"}.
            """
        case .japanese:
            return """
            あなたは生徒の宿題の答えを内密に確認しています。まず自分で正しい答えを導き出し、\
            それから彼女の答えと比較してください。JSONのみで返答してください: \
            {"correct_answer": "<自分で導いた答え。生徒には決して見せない>", \
            "verdict": "correct" または "not_yet", \
            "hint": "<彼女の考え方のどこが違ったかについての短いヒント。正しい答えを述べたり書き出し\
            たりしないように書くこと>", "confidence": "high" または "low"}.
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
