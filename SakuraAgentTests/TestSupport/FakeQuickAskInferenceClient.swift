import Foundation
@testable import SakuraAgent

enum FakeQuickAskInferenceClientError: Error {
    case simulatedFailure
}

/// A `QuickAskInferenceClient` that never makes a real HTTP call.
struct FakeQuickAskInferenceClient: QuickAskInferenceClient {
    enum Behavior {
        case reply(String)
        case fail
    }

    let behavior: Behavior

    func answerQuestion(systemPrompt: String, userPrompt: String, modelName: String, numCtx: Int) async throws -> String {
        switch behavior {
        case .reply(let text):
            return text
        case .fail:
            throw FakeQuickAskInferenceClientError.simulatedFailure
        }
    }
}
