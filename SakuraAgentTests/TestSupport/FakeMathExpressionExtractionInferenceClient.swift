import Foundation
@testable import SakuraAgent

enum FakeMathExpressionExtractionInferenceClientError: Error {
    case simulatedFailure
}

/// A `MathExpressionExtractionInferenceClient` that never makes a real HTTP call.
struct FakeMathExpressionExtractionInferenceClient: MathExpressionExtractionInferenceClient {
    enum Behavior {
        case reply(String)
        case fail
    }

    let behavior: Behavior

    func extract(systemPrompt: String, userPrompt: String, modelName: String, numCtx: Int) async throws -> String {
        switch behavior {
        case .reply(let text):
            return text
        case .fail:
            throw FakeMathExpressionExtractionInferenceClientError.simulatedFailure
        }
    }
}
