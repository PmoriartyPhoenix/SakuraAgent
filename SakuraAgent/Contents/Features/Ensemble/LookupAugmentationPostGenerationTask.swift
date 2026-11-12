import Foundation
import ManifoldKit

/// Part of the Ensemble: after an answer finishes, if the question reads as
/// something the web could help with (what a sakura tree looks like, a
/// recipe, how to do something) and the model didn't already search, this
/// runs the web search itself so the results — and the keyword graph built
/// from them by `KeywordGraphPostGenerationTask`, which must run after this
/// task — are available to browse. It never opens any UI; the toolbar's
/// graph button just starts glowing (see `VisualSearchStore.hasUnseenResults`).
nonisolated struct LookupAugmentationPostGenerationTask: PostGenerationTask {
    let ensembleSettings: EnsembleSettingsStore
    /// `true` while a panel turn is in flight — the panel's web agent has
    /// already searched, so there's nothing to augment.
    let isPanelTurn: @Sendable () async -> Bool
    let intentDetector: LookupIntentDetector
    let getMessages: @Sendable () async -> [ChatMessage]
    /// Whether the active mode currently allows web search at all.
    let isWebSearchAllowed: @Sendable () async -> Bool
    /// The active mode's site restriction (Website Helper's `wix.com`), so
    /// augmentation never searches outside what the model itself could.
    let getSiteRestriction: @Sendable () async -> String?
    /// Whether this round already captured results — i.e. the model called
    /// a search tool itself, so there's nothing to augment.
    let hasCapturedResultsThisRound: @Sendable () async -> Bool
    let performWebSearch: @Sendable (String) async -> Void

    private static let maximumQueryCharacters = 200

    func run(message: ChatMessage, session: ChatSession) async throws {
        guard ensembleSettings.isEnabled, !(await isPanelTurn()) else { return }
        guard message.role == .assistant, message.hasVisibleContent else { return }
        guard await isWebSearchAllowed(), !(await hasCapturedResultsThisRound()) else { return }

        let messages = await getMessages()
        guard
            let index = messages.firstIndex(where: { $0.id == message.id }),
            index > 0,
            messages[index - 1].role == .user
        else { return }
        let userMessage = messages[index - 1].content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !userMessage.isEmpty, intentDetector.detect(in: userMessage) != .none else { return }

        let query = CategorizedWebSearchToolSource.effectiveQuery(
            for: String(userMessage.prefix(Self.maximumQueryCharacters)),
            siteRestriction: await getSiteRestriction()
        )
        await performWebSearch(query)
    }
}
