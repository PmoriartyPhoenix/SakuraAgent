import Foundation
import ManifoldKit

/// Registered on `ChatViewModel.postGenerationTasks` alongside
/// `AnswerVerificationPostGenerationTask`: after each assistant turn, asks
/// `UserPreferenceExtractor` whether the exchange that just completed
/// revealed anything durable about the user, and upserts whatever comes
/// back into `UserPreferenceMemoryStore`. Runs unconditionally — no
/// Settings toggle, same "just part of what the app does" treatment as
/// mode/language detection.
nonisolated struct UserPreferenceLearningPostGenerationTask: PostGenerationTask {
    let store: UserPreferenceMemoryStore
    let extractor: UserPreferenceExtractor
    let getMessages: @Sendable () async -> [ChatMessage]
    /// Rebuilds the system prompt so a learning from this turn is visible
    /// starting with the *next* turn, not just whenever a mode switch
    /// happens to call `applyModeAndLanguage()` anyway.
    let onPreferencesChanged: @Sendable () async -> Void

    func run(message: ChatMessage, session: ChatSession) async throws {
        guard message.role == .assistant, message.hasVisibleContent else { return }

        let messages = await getMessages()
        guard
            let index = messages.firstIndex(where: { $0.id == message.id }),
            index > 0
        else { return }
        let precedingMessage = messages[index - 1]
        guard precedingMessage.role == .user else { return }

        let existingKeys = await store.allKeys()
        let learned = await extractor.extract(
            userMessage: precedingMessage.content,
            assistantReply: message.content,
            existingKeys: existingKeys
        )
        guard !learned.isEmpty else { return }
        for fact in learned {
            await store.upsert(key: fact.key, category: fact.category, value: fact.value)
        }
        await onPreferencesChanged()
    }
}
