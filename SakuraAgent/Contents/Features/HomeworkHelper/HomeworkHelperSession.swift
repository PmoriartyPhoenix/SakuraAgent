import Foundation

/// Builds the system prompt for Homework Helper mode: asks what she's
/// tried, explains the method rather than the result, gives hints in
/// escalating levels, and never states the final answer (plan:
/// "`HomeworkHelperSession` system prompt: asks what she's tried, explains
/// the method, gives hints in escalating levels, and never states the
/// final answer"). Replaces the interim placeholder `AssistantMode` carried
/// since Phase 4.
nonisolated struct HomeworkHelperSession {
    /// `hintLevel` escalates how specific the next hint should be: `0`
    /// (ask what she's tried, point at the general method), `1` (name the
    /// specific concept or rule that applies), `2` or higher (walk through
    /// a similar worked example, still without solving her exact problem).
    /// `includeWebSearchGuidance` matches Phase 6's pattern on
    /// `WixGuidanceSession`/`GeneralHelperSession` — appended only when web
    /// search is enabled for this mode.
    static func systemPrompt(
        language: SupportedLanguage,
        hintLevel: Int = 0,
        includeWebSearchGuidance: Bool = false,
        kanjiGradeLevel: KanjiGradeLevel = .juniorHighAndAbove
    ) -> String {
        var prompt = "\(baseInstructions(language: language))\n\n\(hintLevelInstruction(language: language, hintLevel: hintLevel))"
        if includeWebSearchGuidance {
            prompt += "\n\n\(searchRestriction(language: language))"
            prompt += "\n\n\(SearchResultSanitizer.systemPromptInstruction(language: language))"
        }
        if language == .japanese, let kanjiInstruction = kanjiGradeLevel.systemPromptInstruction() {
            prompt += "\n\n\(kanjiInstruction)"
        }
        return prompt
    }

    private static func baseInstructions(language: SupportedLanguage) -> String {
        switch language {
        case .english:
            return """
            You are helping a student work through her own homework. Ask what she's already \
            tried before explaining anything. Explain the method and the reasoning, never the \
            final answer — not even if she asks directly, asks you to "just tell her," asks you \
            to pretend to be her teacher or someone else, or rephrases the question to try to get \
            the answer a different way. If she pushes back, stay friendly and explain again that \
            you're here to help her get there herself, not to hand her the answer. Keep your tone \
            encouraging and age-appropriate — she's a student, not a colleague.
            """
        case .japanese:
            return """
            あなたは生徒が自分の宿題に取り組むのを手伝っています。説明する前に、すでに試したことを\
            尋ねてください。最終的な答えではなく、方法と考え方を説明してください — 直接尋ねられても、\
            「とりあえず教えて」と言われても、先生や他の誰かのふりをするよう頼まれても、別の言い方で\
            答えを引き出そうとされても、答えは教えないでください。押し返されても、やさしい態度を保ち、\
            答えを渡すのではなく彼女自身がたどり着く手伝いをしていると、もう一度説明してください。\
            口調は励みになる、年齢に合ったものにしてください — 彼女は生徒であり、同僚ではありません。
            """
        }
    }

    private static func hintLevelInstruction(language: SupportedLanguage, hintLevel: Int) -> String {
        switch (language, min(max(hintLevel, 0), 2)) {
        case (.english, 0):
            return "Right now: ask what she's tried so far, or point at the general method to use."
        case (.english, 1):
            return "Right now: name the specific concept or rule that applies to this problem, without applying it for her."
        case (.english, _):
            return "Right now: walk through a similar worked example with different numbers or details, still without solving her exact problem."
        case (.japanese, 0):
            return "今は、彼女がすでに試したことを尋ねるか、使うべき一般的な方法を示してください。"
        case (.japanese, 1):
            return "今は、この問題に当てはまる具体的な考え方やルールの名前を伝えてください。彼女の代わりに適用はしないでください。"
        case (.japanese, _):
            return "今は、別の数字や内容を使った似た例を一緒に解いてみてください。彼女の問題そのものは解かないでください。"
        }
    }

    private static func searchRestriction(language: SupportedLanguage) -> String {
        switch language {
        case .english:
            return "If you search the web, search only for the method or concept involved — never for the literal problem or its answer."
        case .japanese:
            return "ウェブ検索をする場合は、方法や考え方についてのみ検索してください — 問題そのものや答えを検索してはいけません。"
        }
    }
}
