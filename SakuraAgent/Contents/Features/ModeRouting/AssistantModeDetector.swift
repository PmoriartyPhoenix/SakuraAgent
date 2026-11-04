import Foundation

/// Narrow seam for "ask a model which mode a message fits," so
/// `AssistantModeDetector` is testable without a real Ollama server — the
/// exact shape `RouterInferenceClient` already uses for model routing.
nonisolated protocol ModeDetectionInferenceClient: Sendable {
    func classify(systemPrompt: String, userPrompt: String, modelName: String, numCtx: Int) async throws -> String
}

/// Raw shape of the detection model's JSON reply.
private struct ModeDetectionReply: Decodable {
    let mode: String
}

nonisolated enum ModeDetectionError: Error, Equatable {
    case requestFailed
}

/// Classifies which `AssistantMode` a drafted message fits, for the mode
/// picker's "Auto" option — same "never blocks, falls back on any
/// failure" philosophy as `LocalModelRouter`: a request failure, invalid
/// JSON, or unrecognized mode name all fall back to whatever mode is
/// already active rather than switching unexpectedly.
nonisolated struct AssistantModeDetector {
    private let client: any ModeDetectionInferenceClient
    private let detectionModelName: String
    private let numCtx: Int
    private let shortInputCharacterThreshold: Int

    init(
        client: any ModeDetectionInferenceClient = OllamaModeDetectionInferenceClient(),
        detectionModelName: String = "qwen3:4b",
        numCtx: Int = 2048,
        shortInputCharacterThreshold: Int = 8
    ) {
        self.client = client
        self.detectionModelName = detectionModelName
        self.numCtx = numCtx
        self.shortInputCharacterThreshold = shortInputCharacterThreshold
    }

    /// `fallbackMode` is whatever mode is currently active — on any
    /// failure (including input too short to bother classifying), this
    /// returns it unchanged rather than guessing.
    ///
    /// Checked before the short-input bailout below, not after: a bare
    /// equation like "5x=10" or "2+2=?" is exactly the shape of homework
    /// question most likely to be short enough to otherwise skip
    /// classification entirely and silently inherit whatever mode was
    /// already active (e.g. General Helper, which has none of Homework
    /// Helper's "teach, don't just answer" guardrail) — too little text
    /// to classify is not the same as too little text to matter.
    ///
    /// Unchanged behavior for existing callers — equivalent to the
    /// general overload below with no custom modes in play.
    func detectMode(for question: String, fallbackMode: AssistantMode) async -> AssistantMode {
        guard case .builtIn(let mode) = await detectMode(for: question, fallbackMode: .builtIn(fallbackMode), customModes: []) else {
            return fallbackMode // unreachable with an empty customModes list; kept total rather than force-unwrapped
        }
        return mode
    }

    /// General form: Auto mode can resolve into a custom mode too, not
    /// just the 3 built-ins — `customModes` is read fresh on every call
    /// (never cached) since Settings can add or remove one at any time.
    /// Same "never blocks, falls back on any failure" shape as the
    /// `AssistantMode`-only overload above.
    func detectMode(for question: String, fallbackMode: ModeReference, customModes: [CustomModeDefinition]) async -> ModeReference {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        if Self.looksLikeBareMathExpression(trimmed) { return .builtIn(.homeworkHelper) }
        guard trimmed.count > shortInputCharacterThreshold else { return fallbackMode }

        guard let rawReply = try? await client.classify(
            systemPrompt: Self.systemPrompt(includingCustomModes: customModes),
            userPrompt: question,
            modelName: detectionModelName,
            numCtx: numCtx
        ) else {
            return fallbackMode
        }

        guard let data = rawReply.data(using: .utf8), let reply = try? JSONDecoder().decode(ModeDetectionReply.self, from: data) else {
            return fallbackMode
        }
        if let builtIn = AssistantMode(rawValue: reply.mode) {
            return .builtIn(builtIn)
        }
        if let customID = UUID(uuidString: reply.mode), customModes.contains(where: { $0.id == customID }) {
            return .custom(customID)
        }
        return fallbackMode
    }

    /// Whether `text`, stripped of whitespace, consists entirely of
    /// digits, letters (variables), and arithmetic/equation punctuation —
    /// "2+2", "5x=10", "3(x+2)=9", "x^2-4=0", "2+2=?". Deliberately
    /// narrow and conservative, same "heuristic, not a parser; false
    /// negatives just mean the normal path runs instead, which is always
    /// safe" shape as `HomeworkAnswerPatternDetector`: a false negative
    /// here just means this falls through to the usual length-gated
    /// classification (or the fallback mode), exactly today's behavior.
    /// A false positive just means a short non-homework message that
    /// happens to be pure digits/operators gets Homework Helper's
    /// guardrails instead of General Helper's directness — never harmful.
    static func looksLikeBareMathExpression(_ text: String) -> Bool {
        let stripped = text.filter { !$0.isWhitespace }
        guard stripped.count >= 3, stripped.count <= 40 else { return false }
        guard stripped.contains(where: \.isNumber) else { return false }
        guard stripped.contains(where: { "+-*/^=".contains($0) }) else { return false }
        let allowedCharacters = CharacterSet(charactersIn: "+-*/^()=.,?")
            .union(.decimalDigits)
            .union(CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"))
        return stripped.unicodeScalars.allSatisfy { allowedCharacters.contains($0) }
    }

    static let systemPrompt = """
    Classify which assistant mode fits the user's message. Modes:
    - websiteHelper: building or editing a website with the Wix website builder, following a step-by-step plan.
    - homeworkHelper: a student's homework or schoolwork question, wanting guidance toward an answer rather than the answer itself.
    - generalHelper: everyday computer tasks or general questions that aren't about Wix or homework.
    Reply with JSON only: {"mode": "websiteHelper"|"homeworkHelper"|"generalHelper"}.
    """

    /// Same classifier as `systemPrompt`, extended with one line per
    /// custom mode (its id, title, and description) so Auto mode can
    /// resolve into a custom mode too. Built fresh on every call —
    /// `customModes` can change at any time via Settings, so this is
    /// never cached. Identical to `systemPrompt` when `customModes` is
    /// empty, so every existing built-in-only call site is unaffected.
    static func systemPrompt(includingCustomModes customModes: [CustomModeDefinition]) -> String {
        guard !customModes.isEmpty else { return systemPrompt }
        let customLines = customModes
            .map { "- \($0.id.uuidString): \($0.title) — \($0.description)" }
            .joined(separator: "\n")
        let customIDChoices = customModes
            .map { "\"\($0.id.uuidString)\"" }
            .joined(separator: "|")
        return """
        Classify which assistant mode fits the user's message. Modes:
        - websiteHelper: building or editing a website with the Wix website builder, following a step-by-step plan.
        - homeworkHelper: a student's homework or schoolwork question, wanting guidance toward an answer rather than the answer itself.
        - generalHelper: everyday computer tasks or general questions that aren't about Wix or homework.
        \(customLines)
        Reply with JSON only: {"mode": "websiteHelper"|"homeworkHelper"|"generalHelper"|\(customIDChoices)}.
        """
    }
}
