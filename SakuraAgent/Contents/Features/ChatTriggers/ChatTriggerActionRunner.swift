import Foundation

private struct TextTransformReply: Decodable {
    let result: String
}

/// Runs a `ChatTriggerAction`'s instruction against a piece of text.
///
/// Two different jobs, not one (see `DictionaryLookupStore`'s header for
/// the same split applied to kyōiku-kanji): a clean single-word/kanji
/// dictionary hit answers `.translate`/`.kanjiLookup` instantly, no LLM
/// call. Anything the dictionary can't answer outright still goes to the
/// LLM, but grounded with whatever partial dictionary matches exist —
/// reference data the model can draw on, never a style constraint.
nonisolated struct ChatTriggerActionRunner {
    private let client: any TextTransformInferenceClient
    private let dictionary: DictionaryLookupStore
    private let modelName: String
    private let numCtx: Int

    init(
        client: any TextTransformInferenceClient = OllamaTextTransformInferenceClient(),
        dictionary: DictionaryLookupStore = DictionaryLookupStore(),
        modelName: String = "qwen3:8b",
        numCtx: Int = 2048
    ) {
        self.client = client
        self.dictionary = dictionary
        self.modelName = modelName
        self.numCtx = numCtx
    }

    /// `nil` means the action failed outright — the dictionary had nothing
    /// usable and the LLM call also failed or returned something
    /// unparseable. Callers show an inline retry affordance rather than
    /// silently doing nothing (see `MainChatWindowView`'s chat-trigger
    /// banner).
    func run(action: ChatTriggerAction, kind: ChatTriggerKind, on text: String) async -> String? {
        if let dictionaryAnswer = dictionaryAnswer(for: kind, text: text) {
            return dictionaryAnswer
        }

        let systemPrompt = Self.buildSystemPrompt(instruction: action.instruction, groundingContext: dictionaryGroundingContext(for: text))
        guard
            let raw = try? await client.transform(systemPrompt: systemPrompt, userPrompt: text, modelName: modelName, numCtx: numCtx),
            let data = raw.data(using: .utf8),
            let reply = try? JSONDecoder().decode(TextTransformReply.self, from: data),
            !reply.result.isEmpty
        else {
            return nil
        }
        return reply.result
    }

    /// Only a *clean* single-word/kanji hit short-circuits the LLM —
    /// `lookup`/`lookupByGloss`'s match has to equal the whole input, not
    /// just contain a word from it (that's what `dictionaryGroundingContext`
    /// below is for instead).
    private func dictionaryAnswer(for kind: ChatTriggerKind, text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        switch kind {
        case .kanjiLookup:
            guard let entry = dictionary.lookupEitherDirection(trimmed).first else { return nil }
            return "\(entry.displayForm) (\(entry.reading)) — \(entry.glosses.joined(separator: "; "))"
        case .translate:
            if let entry = dictionary.lookup(trimmed).first(where: { $0.kanji == trimmed || $0.reading == trimmed }), let gloss = entry.glosses.first {
                return gloss
            }
            if let entry = dictionary.lookupByGloss(trimmed).first(where: { candidate in
                candidate.glosses.contains { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
            }) {
                return entry.displayForm
            }
            return nil
        case .custom, .statusCheck, .statusCheckResults:
            return nil
        }
    }

    /// Looks up every Latin word plus the whole text as one unit (the
    /// latter covers multi-character kanji compounds, since Japanese text
    /// has no word spaces for the per-word split to find). Not exhaustive —
    /// just whatever grounding is cheap to gather before the LLM call.
    private func dictionaryGroundingContext(for text: String) -> String? {
        var seen = Set<DictionaryEntry>()
        var lines: [String] = []
        func addIfNew(_ entry: DictionaryEntry?) {
            guard let entry, seen.insert(entry).inserted else { return }
            lines.append("\(entry.displayForm) (\(entry.reading)) — \(entry.glosses.joined(separator: "; "))")
        }
        addIfNew(dictionary.lookupEitherDirection(text).first)
        let words = text.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        for word in words {
            addIfNew(dictionary.lookupEitherDirection(word).first)
        }
        guard !lines.isEmpty else { return nil }
        return lines.joined(separator: "\n")
    }

    private static func buildSystemPrompt(instruction: String, groundingContext: String?) -> String {
        var prompt = "\(instruction) Reply with JSON only: {\"result\": \"<the transformed text>\"}."
        if let groundingContext {
            prompt += "\n\nDictionary reference, use it if relevant and ignore it if not:\n\(groundingContext)"
        }
        return prompt
    }
}
