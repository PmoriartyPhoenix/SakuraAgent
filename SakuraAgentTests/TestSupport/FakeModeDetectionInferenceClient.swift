import Foundation
@testable import SakuraAgent

enum FakeModeDetectionInferenceClientError: Error {
    case simulatedFailure
}

/// A `ModeDetectionInferenceClient` that never makes a real HTTP call —
/// same shape as `FakeRouterInferenceClient`.
struct FakeModeDetectionInferenceClient: ModeDetectionInferenceClient {
    enum Behavior {
        case reply(String)
        case fail
    }

    let behavior: Behavior

    func classify(systemPrompt: String, userPrompt: String, modelName: String, numCtx: Int) async throws -> String {
        switch behavior {
        case .reply(let text): return text
        case .fail: throw FakeModeDetectionInferenceClientError.simulatedFailure
        }
    }
}
