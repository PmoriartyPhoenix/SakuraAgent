import Foundation
@testable import SakuraAgent

enum FakeStepGuidanceInferenceClientError: Error {
    case simulatedFailure
}

/// A `StepGuidanceInferenceClient` that never makes a real HTTP call.
struct FakeStepGuidanceInferenceClient: StepGuidanceInferenceClient {
    enum Behavior {
        case reply(String)
        case fail
    }

    let behavior: Behavior

    func generateGuidance(systemPrompt: String, userPrompt: String, modelName: String, numCtx: Int) async throws -> String {
        switch behavior {
        case .reply(let text):
            return text
        case .fail:
            throw FakeStepGuidanceInferenceClientError.simulatedFailure
        }
    }
}
