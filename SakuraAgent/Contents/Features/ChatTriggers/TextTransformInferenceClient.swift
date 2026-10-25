import Foundation

/// Narrow seam for "ask a model to transform text per an instruction," so
/// `ChatTriggerActionRunner` is testable without a real Ollama server —
/// same shape as `MathExpressionExtractionInferenceClient`.
nonisolated protocol TextTransformInferenceClient: Sendable {
    func transform(systemPrompt: String, userPrompt: String, modelName: String, numCtx: Int) async throws -> String
}
