import Foundation

/// The messages the Guide panel sends on the user's behalf when they jump to, revisit or finish a
/// step, so the assistant carries on from that step. Written in the reply language; the panel
/// updates the progress itself first, so the assistant only has to follow.
nonisolated enum GuideNavigationPrompt {
    static func start(stepTitle: String, isRevisit: Bool, language: SupportedLanguage) -> String {
        switch (language, isRevisit) {
        case (.english, false): "Let's work on this step now: \"\(stepTitle)\"."
        case (.english, true): "I'd like to go back to this step: \"\(stepTitle)\". Please walk me through it again."
        case (.japanese, false): "次はこの手順に進みます：「\(stepTitle)」。"
        case (.japanese, true): "この手順に戻ります：「\(stepTitle)」。もう一度案内してください。"
        }
    }

    static func finished(stepTitle: String, language: SupportedLanguage) -> String {
        switch language {
        case .english: "I finished this step: \"\(stepTitle)\". What's next?"
        case .japanese: "この手順が終わりました：「\(stepTitle)」。次は何をしますか？"
        }
    }
}
