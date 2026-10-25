import Foundation
@testable import SakuraAgent

enum FakeChatTriggerRuleSuggestionInferenceClientError: Error {
    case simulatedFailure
}

/// A `ChatTriggerRuleSuggestionInferenceClient` that never makes a real
/// HTTP call — same shape as `FakeMathExpressionExtractionInferenceClient`.
struct FakeChatTriggerRuleSuggestionInferenceClient: ChatTriggerRuleSuggestionInferenceClient {
    enum Behavior {
        case reply(String)
        case fail
    }

    let behavior: Behavior

    func suggest(systemPrompt: String, userPrompt: String, modelName: String, numCtx: Int) async throws -> String {
        switch behavior {
        case .reply(let text):
            return text
        case .fail:
            throw FakeChatTriggerRuleSuggestionInferenceClientError.simulatedFailure
        }
    }
}
