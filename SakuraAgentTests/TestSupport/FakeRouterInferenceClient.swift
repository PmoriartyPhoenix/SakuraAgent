import Foundation
@testable import SakuraAgent

enum FakeRouterInferenceClientError: Error {
    case simulatedFailure
}

/// A `RouterInferenceClient` that never makes a real HTTP call.
struct FakeRouterInferenceClient: RouterInferenceClient {
    enum Behavior {
        case reply(String)
        case fail
    }

    let behavior: Behavior

    func classify(systemPrompt: String, userPrompt: String, modelName: String, numCtx: Int) async throws -> String {
        switch behavior {
        case .reply(let text):
            return text
        case .fail:
            throw FakeRouterInferenceClientError.simulatedFailure
        }
    }
}
