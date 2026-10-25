import Foundation
@testable import SakuraAgent

enum FakeTextTransformInferenceClientError: Error {
    case simulatedFailure
}

/// A `TextTransformInferenceClient` that never makes a real HTTP call —
/// same shape as `FakeMathExpressionExtractionInferenceClient`.
struct FakeTextTransformInferenceClient: TextTransformInferenceClient {
    enum Behavior {
        case reply(String)
        case fail
    }

    let behavior: Behavior

    func transform(systemPrompt: String, userPrompt: String, modelName: String, numCtx: Int) async throws -> String {
        switch behavior {
        case .reply(let text):
            return text
        case .fail:
            throw FakeTextTransformInferenceClientError.simulatedFailure
        }
    }
}
