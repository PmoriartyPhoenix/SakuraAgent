import Foundation
import ManifoldKit

/// Registered on `ChatViewModel.postGenerationTasks` alongside
/// `AnswerVerificationPostGenerationTask`: speaks each completed assistant
/// reply aloud via `speak`, when `readAloudSettings.isEnabled`.
nonisolated struct ReadAloudPostGenerationTask: PostGenerationTask {
    let readAloudSettings: ReadAloudSettingsStore
    let getCurrentLanguage: @Sendable () async -> SupportedLanguage
    let speak: @Sendable (String, SupportedLanguage) async -> Void

    /// English/Japanese only (SakuraAgent's two supported languages), so the
    /// voice matches whichever one the reply actually came back in rather
    /// than whatever the UI's language selector currently shows — a mode set
    /// to Japanese can still get a short English reply (and vice versa), and
    /// `InputLanguageDetector` already does exactly this detection for
    /// typed input.
    private static let languageDetector = InputLanguageDetector()

    func run(message: ChatMessage, session: ChatSession) async throws {
        guard readAloudSettings.isEnabled else { return }
        guard message.role == .assistant, message.hasVisibleContent else { return }
        let language: SupportedLanguage
        if let detected = Self.languageDetector.detectLanguage(in: message.content) {
            language = detected
        } else {
            language = await getCurrentLanguage()
        }
        await speak(message.content, language)
    }
}
