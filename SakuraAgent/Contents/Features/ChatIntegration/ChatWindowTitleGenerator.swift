import Foundation

/// Asks the orchestrating (main chat) model for a one-to-two-word summary of
/// the user's first question, used as the chat window's title. Same
/// `{"result": "<string>"}` one-shot convention as the chat-trigger text
/// transforms; returns `nil` on any failure so the caller keeps its
/// "New Chat N" title instead.
nonisolated struct ChatWindowTitleGenerator: Sendable {
    private let client: any TextTransformInferenceClient

    private static let systemPrompt = """
        You name chat windows. Summarize the user's question as a title of one or two words, \
        in the same language as the question. Reply with only the title: no quotes, no \
        punctuation, no explanation.
        """

    init(client: any TextTransformInferenceClient = OllamaTextTransformInferenceClient()) {
        self.client = client
    }

    func title(forQuestion question: String, modelName: String) async -> String? {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let raw = try? await client.transform(
            systemPrompt: Self.systemPrompt,
            userPrompt: String(trimmed.prefix(500)),
            modelName: modelName,
            numCtx: 2048
        ) else { return nil }
        // The client constrains the reply to {"result": "..."}; unwrap it.
        guard let data = raw.data(using: .utf8),
              let reply = try? JSONDecoder().decode(Reply.self, from: data)
        else { return nil }
        return Self.cleaned(reply.result)
    }

    private struct Reply: Decodable {
        let result: String
    }

    /// Strips quotes/punctuation and keeps at most two words, since a small
    /// model doesn't always obey the length limit.
    static func cleaned(_ raw: String) -> String? {
        let unwanted = CharacterSet.punctuationCharacters.union(.symbols).union(.whitespacesAndNewlines)
        let words = raw
            .split(whereSeparator: \.isWhitespace)
            .map { $0.trimmingCharacters(in: unwanted) }
            .filter { !$0.isEmpty }
            .prefix(2)
        guard !words.isEmpty else { return nil }
        return words.joined(separator: " ")
    }
}
