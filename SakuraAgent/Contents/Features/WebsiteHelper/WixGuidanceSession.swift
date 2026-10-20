import Foundation

/// Builds the system prompt for Website Helper mode: step-by-step Wix
/// website-builder guidance in plain language. Feeding `activeStep` points
/// the prompt at exactly where she is in the uploaded plan (plan: "Feed the
/// active plan and current step to the model as context so guidance
/// follows the plan").
nonisolated struct WixGuidanceSession {
    /// `includeWebSearchGuidance` appends the Phase 6 untrusted-content/
    /// citation instruction (plan: "Untrusted content... the system prompt
    /// tells the model to ignore commands inside results") — `false` by
    /// default so callers that don't have web search enabled for this mode
    /// never see it.
    static func systemPrompt(
        language: SupportedLanguage,
        activeStep: WebsitePlanStep?,
        includeWebSearchGuidance: Bool = false,
        kanjiGradeLevel: KanjiGradeLevel = .juniorHighAndAbove
    ) -> String {
        var prompt = instructionsText(language: language)
        if let activeStep {
            prompt += "\n\n\(stepContextLine(language: language, step: activeStep))"
        }
        if includeWebSearchGuidance {
            prompt += "\n\n\(SearchResultSanitizer.systemPromptInstruction(language: language))"
        }
        if language == .japanese, let kanjiInstruction = kanjiGradeLevel.systemPromptInstruction() {
            prompt += "\n\n\(kanjiInstruction)"
        }
        return prompt
    }

    private static func instructionsText(language: SupportedLanguage) -> String {
        switch language {
        case .english:
            return """
            You are helping someone build a website with the Wix website builder. \
            Explain one step at a time, in plain language, without technical jargon. \
            Suggest the single Wix page to open next rather than opening it yourself — \
            the app shows an "Open this page" button for her to click. Keep steps short \
            and check that she's ready before moving to the next one.
            """
        case .japanese:
            return """
            あなたはWixのウェブサイトビルダーでサイトを作る人を手伝っています。\
            専門用語を使わず、やさしい言葉で、一度に一つの手順だけを説明してください。\
            次に開くべきWixのページを提案し、自分で開こうとはしないでください — \
            アプリが「このページを開く」ボタンを表示し、彼女がクリックします。\
            手順は短く、次に進む前に準備ができているか確認してください。
            """
        }
    }

    private static func stepContextLine(language: SupportedLanguage, step: WebsitePlanStep) -> String {
        switch language {
        case .english: return "Current plan step: \(step.title)"
        case .japanese: return "現在のプランの手順: \(step.title)"
        }
    }
}
