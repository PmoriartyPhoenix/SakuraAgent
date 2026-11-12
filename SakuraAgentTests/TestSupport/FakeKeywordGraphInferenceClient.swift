import Foundation
@testable import SakuraAgent

enum FakeKeywordGraphInferenceClientError: Error {
    case simulatedFailure
}

/// A `KeywordGraphInferenceClient` that never makes a real HTTP call — same
/// shape as `FakeChatTriggerRuleSuggestionInferenceClient`.
struct FakeKeywordGraphInferenceClient: KeywordGraphInferenceClient {
    enum Behavior {
        case reply(String)
        case fail
    }

    let behavior: Behavior

    func generateGraph(systemPrompt: String, userPrompt: String, modelName: String, numCtx: Int) async throws -> String {
        switch behavior {
        case .reply(let text): return text
        case .fail: throw FakeKeywordGraphInferenceClientError.simulatedFailure
        }
    }
}
