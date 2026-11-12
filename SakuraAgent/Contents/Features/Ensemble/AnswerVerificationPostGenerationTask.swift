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
    /// `true` while a panel turn is in flight — the panel already did this
    /// turn's checking up front, so the after-the-fact check is skipped.
    let isPanelTurn: @Sendable () async -> Bool
    let verifier: EnsembleVerifier
    let getMessages: @Sendable () async -> [ChatMessage]
    let getCurrentMode: @Sendable () async -> AssistantMode
    let getCurrentLanguage: @Sendable () async -> SupportedLanguage
    /// The model that just answered, read from `viewModel.selectedEndpoint?.modelName`
    /// at the time this task runs — passed to `EnsembleVerifier` so the
    /// auto router it sends the check to can exclude that exact model.
    let getAnsweringModelName: @Sendable () async -> String?
    /// Same learned-preferences block `ChatRuntimeCoordinator` folds into
    /// `viewModel.systemPrompt` for the primary model, read fresh so the
    /// checker model `EnsembleVerifier` routes to sees the identical
    /// context rather than an independently-decided subset of it — the
    /// two must never disagree about what's known about the user.
    let getUserPreferencesContext: @Sendable () async -> String?

    func run(message: ChatMessage, session: ChatSession) async throws {
        guard ensembleSettings.isEnabled, !(await isPanelTurn()) else { return }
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
        let answeringModelName = await getAnsweringModelName()
        let userPreferencesContext = await getUserPreferencesContext()

        await verifier.verify(
            userMessage: precedingMessage.content,
            assistantReply: message.content,
            mode: mode,
            language: language,
            answeringModelName: answeringModelName,
            userPreferencesContext: userPreferencesContext,
            statusReporter: statusReporter
        )
    }
}
