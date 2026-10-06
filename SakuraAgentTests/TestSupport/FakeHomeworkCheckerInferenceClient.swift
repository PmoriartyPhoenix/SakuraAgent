import Foundation
@testable import SakuraAgent

enum FakeHomeworkCheckerInferenceClientError: Error {
    case simulatedFailure
}

/// A `HomeworkCheckerInferenceClient` that never makes a real HTTP call.
struct FakeHomeworkCheckerInferenceClient: HomeworkCheckerInferenceClient {
    enum Behavior {
        case reply(String)
        case fail
    }

    let behavior: Behavior

    func checkAnswer(systemPrompt: String, userPrompt: String, modelName: String, numCtx: Int) async throws -> String {
        switch behavior {
        case .reply(let text):
            return text
        case .fail:
            throw FakeHomeworkCheckerInferenceClientError.simulatedFailure
        }
    }
}
