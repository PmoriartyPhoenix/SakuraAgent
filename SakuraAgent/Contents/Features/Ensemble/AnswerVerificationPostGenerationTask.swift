import Foundation
import ManifoldKit

/// Registered on `ChatViewModel.postGenerationTasks`: ManifoldKit calls
/// `run(message:session:)` sequentially, off `@MainActor`, after each
/// assistant turn's stream closes and the message is persisted — exactly
/// the "sequential, after the fact" point `EnsembleVerifier` needs. The
/// `get*` closures hop back to `@MainActor` to read `ChatRuntimeCoordinator`'s
/// current state; none of them are frozen at registration time, since mode
/// and language can change between turns.
nonisolated struct AnswerVerificationPostGenerationTask: PostGenerationTask {
    let ensembleSettings: EnsembleSettingsStore
    let statusReporter: EnsembleStatusReporter
    let verifier: EnsembleVerifier
    let getMessages: @Sendable () async -> [ChatMessage]
    let getCurrentMode: @Sendable () async -> AssistantMode
    let getCurrentLanguage: @Sendable () async -> SupportedLanguage

    func run(message: ChatMessage, session: ChatSession) async throws {
        guard ensembleSettings.isEnabled else { return }
        guard message.role == .assistant, message.hasVisibleContent else { return }

        let messages = await getMessages()
        guard
            let index = messages.firstIndex(where: { $0.id == message.id }),
            index > 0
        else { return }
        let precedingMessage = messages[index - 1]
        guard precedingMessage.role == .user else { return }

        let mode = await getCurrentMode()
        let language = await getCurrentLanguage()

        await verifier.verify(
            userMessage: precedingMessage.content,
            assistantReply: message.content,
            mode: mode,
            language: language,
            statusReporter: statusReporter
        )
    }
}
