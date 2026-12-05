import Foundation
@testable import SakuraAgent

/// Replies with a fixed graph and remembers the prompts it was given, so tests
/// can check what the graph builder told the model.
final class RecordingKeywordGraphInferenceClient: KeywordGraphInferenceClient, @unchecked Sendable {
    private let lock = NSLock()
    private let replyJSON: String
    private var recordedSystemPrompts: [String] = []
    private var recordedUserPrompts: [String] = []

    init(replyJSON: String) {
        self.replyJSON = replyJSON
    }

    var systemPrompts: [String] { lock.withLock { recordedSystemPrompts } }
    var userPrompts: [String] { lock.withLock { recordedUserPrompts } }

    func generateGraph(systemPrompt: String, userPrompt: String, modelName: String, numCtx: Int) async throws -> String {
        lock.withLock {
            recordedSystemPrompts.append(systemPrompt)
            recordedUserPrompts.append(userPrompt)
        }
        return replyJSON
    }
}
