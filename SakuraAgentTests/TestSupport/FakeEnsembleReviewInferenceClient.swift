import Foundation
@testable import SakuraAgent

enum FakeEnsembleReviewInferenceClientError: Error {
    case simulatedFailure
}

struct FakeEnsembleReviewInferenceClient: EnsembleReviewInferenceClient {
    enum Behavior {
        case reply(String)
        case fail
    }

    let behavior: Behavior

    func review(systemPrompt: String, userPrompt: String, modelName: String, numCtx: Int) async throws -> String {
        switch behavior {
        case .reply(let text): return text
        case .fail: throw FakeEnsembleReviewInferenceClientError.simulatedFailure
        }
    }
}
