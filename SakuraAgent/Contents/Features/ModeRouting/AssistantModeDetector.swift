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
    func detectMode(for question: String, fallbackMode: AssistantMode) async -> AssistantMode {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > shortInputCharacterThreshold else { return fallbackMode }

        guard let rawReply = try? await client.classify(
            systemPrompt: Self.systemPrompt,
            userPrompt: question,
            modelName: detectionModelName,
            numCtx: numCtx
        ) else {
            return fallbackMode
        }

        guard
            let data = rawReply.data(using: .utf8),
            let reply = try? JSONDecoder().decode(ModeDetectionReply.self, from: data),
            let mode = AssistantMode(rawValue: reply.mode)
        else {
            return fallbackMode
        }
        return mode
    }

    static let systemPrompt = """
    Classify which assistant mode fits the user's message. Modes:
    - websiteHelper: building or editing a website with the Wix website builder, following a step-by-step plan.
    - homeworkHelper: a student's homework or schoolwork question, wanting guidance toward an answer rather than the answer itself.
    - generalHelper: everyday computer tasks or general questions that aren't about Wix or homework.
    Reply with JSON only: {"mode": "websiteHelper"|"homeworkHelper"|"generalHelper"}.
    """
}
