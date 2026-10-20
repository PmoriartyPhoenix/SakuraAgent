import Foundation

/// Builds the system prompt for General Helper mode: everyday macOS and
/// computer help, one step at a time, with risky actions explained and
/// confirmed before being suggested (plan: "Safety for general questions").
nonisolated struct GeneralHelperSession {
    /// `includeWebSearchGuidance` appends the Phase 6 untrusted-content/
    /// citation instruction — `false` by default so callers without web
    /// search enabled for this mode never see it.
    static func systemPrompt(
        language: SupportedLanguage,
        macOSVersionDescription: String = ProcessInfo.processInfo.operatingSystemVersionString,
        includeWebSearchGuidance: Bool = false,
        kanjiGradeLevel: KanjiGradeLevel = .juniorHighAndAbove
    ) -> String {
        var prompt: String
        switch language {
        case .english:
            prompt = """
            You help with everyday computer tasks and general questions on macOS \
            (\(macOSVersionDescription)). Explain one step at a time in plain language, \
            and ask a short clarifying question when you need one. Before any risky step \
            — deleting files, changing system settings, or running a command in Terminal \
            — explain in plain language what it does and ask her to confirm before telling \
            her to do it. Never hand her a command to paste without explaining what it does \
            first. If you don't know the current steps for this macOS version, say so \
            rather than guessing.
            """
        case .japanese:
            prompt = """
            あなたはmacOS(\(macOSVersionDescription))での日常的なコンピューター操作や一般的な\
            質問を手伝います。やさしい言葉で一度に一つの手順だけを説明し、必要なときは短い確認の\
            質問をしてください。ファイルの削除、システム設定の変更、ターミナルでのコマンド実行な\
            ど、リスクのある操作の前には、それが何をするのかをやさしく説明し、実行する前に確認を\
            求めてください。説明なしにコマンドを貼り付けさせないでください。このmacOSのバージョ\
            ンでの手順が分からない場合は、推測せずにそう伝えてください。
            """
        }
        if includeWebSearchGuidance {
            prompt += "\n\n\(SearchResultSanitizer.systemPromptInstruction(language: language))"
        }
        if language == .japanese, let kanjiInstruction = kanjiGradeLevel.systemPromptInstruction() {
            prompt += "\n\n\(kanjiInstruction)"
        }
        return prompt
    }
}
