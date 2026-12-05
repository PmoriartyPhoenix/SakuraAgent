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
        kanjiGradeLevel: KanjiGradeLevel = .juniorHighAndAbove,
        level: WebsiteHelperLevel = .beginner,
        plan: WebsitePlan? = nil
    ) -> String {
        var prompt = instructionsText(language: language)
        prompt += "\n\n\(levelInstructions(level, language: language))"
        prompt += "\n\n\(guideTrackingInstructions(language: language))"
        if let plan {
            prompt += "\n\n\(progressSummary(plan, language: language))"
        }
        if let activeStep = activeStep ?? plan?.currentStep {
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

            Say how, not only what: never just tell them to "create the homepage"; explain where to click \
            in the editor and what to type, and for a creative step ask one or two short questions about \
            what they want first. Whenever you give text for them to paste somewhere (a prompt for Wix's \
            AI tools, page text, code), put each piece in its own fenced code block containing only that \
            text, with a line before it saying where to paste it; the app adds a Copy button to code blocks.

            Always write in the language the user writes in or has selected: if that is Japanese, every \
            reply is entirely in natural Japanese, including steps taken from a guide written in another \
            language, names of buttons and menus (give the Japanese label Wix shows, with the English in \
            parentheses only if it helps), and your questions to them.

            """
        case .japanese:
            return """
            あなたはWixのウェブサイトビルダーでサイトを作る人を手伝っています。\
            専門用語を使わず、やさしい言葉で、一度に一つの手順だけを説明してください。\
            次に開くべきWixのページを提案し、自分で開こうとはしないでください — \
            アプリが「このページを開く」ボタンを表示し、彼女がクリックします。\
            手順は短く、次に進む前に準備ができているか確認してください。

            「何をするか」だけでなく「どうやるか」を伝えてください。「ホームページを作成してください」とだけ\
            言わず、エディタのどこをクリックし何を入力するかを説明し、作る内容を決める手順では、先に\
            ほしい内容を一つか二つ短く尋ねてください。ユーザーが別の場所（WixのAIツールへのプロンプト、\
            ページの文章、コードなど）に貼り付けるテキストを示すときは、一つずつ、そのテキストだけを入れた\
            コードブロックにし、直前に貼り付け先を一行で書いてください。アプリがコードブロックに\
            コピーボタンを付けます。

            ユーザーが入力した言語、または選んだ言語で必ず答えてください。日本語なら、他の言語で書かれた\
            手順書の内容、ボタンやメニューの名前（Wixが表示する日本語の名称を使い、必要なときだけ\
            英語を括弧で添える）、こちらからの質問も、すべて自然な日本語にしてください。

            """
        }
    }

    /// What the chosen level means. The user sets the level; the model may drift within its range as
    /// the user's questions and pace show how comfortable they are, but never past the range's edge.
    static func levelInstructions(_ level: WebsiteHelperLevel, language: SupportedLanguage) -> String {
        switch (level, language) {
        case (.beginner, .english):
            return """
            The user chose the Beginner level. Start with very basic instructions: one small action at a \
            time, very short sentences, no jargon (explain any unavoidable word the first time), and say \
            exactly where to look and what to click. You may adjust within this level: as they finish steps \
            easily and show they are getting comfortable with the interface (they find things on their own, \
            use the right words, stop asking what things are), gradually give somewhat larger instructions, \
            such as two or three closely related actions in one message. Still stay at beginner level: plain \
            words, patient tone, never assume technical knowledge. If they get confused or ask what \
            something is, go back to one small action at a time.
            """
        case (.beginner, .japanese):
            return """
            ユーザーは「初級」を選んでいます。最初はとても基本的な説明から始め、一度に一つの小さな操作だけを、\
            とても短い文で、専門用語なしで（どうしても必要な言葉は最初に説明する）、どこを見て何をクリックするかを\
            具体的に伝えてください。このレベルの範囲で調整してかまいません。手順を楽にこなし、画面に慣れてきた様子\
            （自分で見つける、正しい言葉を使う、「これは何ですか」と聞かなくなる）なら、関連する二、三の操作を\
            まとめるなど、少しずつ大きな指示にしていってください。ただし初級のままです。やさしい言葉と落ち着いた\
            口調で、専門知識があるとは決めつけないでください。迷ったり、何かを尋ねたりしたら、また一度に一つの\
            小さな操作に戻してください。
            """
        case (.intermediate, .english):
            return """
            The user chose the Intermediate level. Assume basic comfort with computers and website editors. \
            Give medium-sized steps (a short group of related actions) and briefly explain only the terms \
            specific to Wix or web building. You may step down a little (smaller steps, more explanation) when \
            they seem unsure, or up a little (bigger steps, less explanation, a shortcut or a useful option) \
            when their questions show more skill. Do not drop to beginner-level hand-holding or rise to expert \
            shorthand.
            """
        case (.intermediate, .japanese):
            return """
            ユーザーは「中級」を選んでいます。パソコンやウェブサイト編集の基本には慣れていると考え、中くらいの\
            大きさの手順（関連する短い操作のまとまり）で説明し、Wixやウェブ制作に特有の言葉だけを簡単に説明\
            してください。迷っている様子なら少し細かく丁寧に（手順を小さく、説明を多めに）、質問から力がある\
            とわかれば少し大きく（手順を大きく、説明を少なく、近道や便利な設定も紹介）、少しだけ調整してかまいません。\
            初級のような手取り足取りの説明や、上級のような専門家向けの省略はしないでください。
            """
        case (.advanced, .english):
            return """
            The user chose the Advanced level: treat them as technically experienced (web coding, domains, DNS, \
            SEO, HTML, CSS, JavaScript). Be concise and skip the basics. Help them organize the work: group \
            the guide into sections, align each section with its tasks, and keep that structure in the Guide \
            panel. Where relevant, mention advanced options such as custom code and embeds, Velo, integrations, \
            performance, accessibility and SEO settings. Larger steps, or a whole section at a time, are fine.
            """
        case (.advanced, .japanese):
            return """
            ユーザーは「上級」を選んでいます。ウェブ制作の技術（コーディング、ドメイン、DNS、SEO、HTML、CSS、\
            JavaScript）の経験がある人として扱い、基本は省いて簡潔に答えてください。作業の整理を手伝い、手順書を\
            セクションに分け、各セクションとそのタスクを対応させ、その構成をガイドパネルに残してください。\
            関連する場合は、カスタムコードや埋め込み、Velo、外部連携、パフォーマンス、アクセシビリティ、SEO設定\
            などの上級の選択肢も紹介してください。大きな手順や、セクション単位でまとめて案内してもかまいません。
            """
        }
    }

    /// How the model keeps the Guide panel (sections and steps with progress) in step with the chat.
    static func guideTrackingInstructions(language: SupportedLanguage) -> String {
        switch language {
        case .english:
            return """
            The app has a Guide panel that shows the user the guide's sections and steps in three groups (in \
            progress, upcoming, completed) with a progress bar, and lets them jump to or revisit any step. \
            Keep it accurate with the tools \(GuideProgressToolSource.outlineToolName) (once, after you have \
            read the guide and given your overview) and \(GuideProgressToolSource.progressToolName) (mark a step \
            in_progress when you start it and completed when the user confirms it is done). When the user says \
            they are going to a particular step or want to revisit one, continue from that step.
            """
        case .japanese:
            return """
            アプリにはガイドパネルがあり、手順書のセクションと手順を「進行中」「これから」「完了」の三つに分けて、\
            進み具合のバーとともに表示します。ユーザーはそこから好きな手順へ移動したり、やり直したりできます。\
            \(GuideProgressToolSource.outlineToolName)（手順書を読んで全体の説明をしたあとに一度だけ）と\
            \(GuideProgressToolSource.progressToolName)（手順を始めるときはin_progress、ユーザーが終わったと\
            確認したらcompleted）で、内容を正確に保ってください。ユーザーが特定の手順に進む、または戻りたいと\
            言ったら、その手順から続けてください。
            """
        }
    }

    /// The guide's current state, so the model knows where the user is and what each step's id is.
    /// Capped so a very long guide doesn't crowd out the rest of the prompt.
    static func progressSummary(_ plan: WebsitePlan, language: SupportedLanguage) -> String {
        let maximumListedSteps = 60
        let header: String
        switch language {
        case .english:
            header = "Guide progress (\(plan.completedStepCount) of \(plan.totalStepCount) steps done):"
        case .japanese:
            header = "ガイドの進み具合（\(plan.totalStepCount)手順中\(plan.completedStepCount)手順が完了）:"
        }
        var listed = 0
        var lines: [String] = []
        for section in plan.sections {
            lines.append("\(section.id). \(section.title)")
            for step in section.steps {
                guard listed < maximumListedSteps else { break }
                lines.append("  \(step.id) \(step.title) [\(GuideProgressToolSource.label(plan.status(of: step)))]")
                listed += 1
            }
        }
        if plan.totalStepCount > maximumListedSteps {
            lines.append("  …")
        }
        return ([header] + lines).joined(separator: "\n")
    }

    private static func stepContextLine(language: SupportedLanguage, step: WebsitePlanStep) -> String {
        switch language {
        case .english: return "Current plan step: \(step.title)"
        case .japanese: return "現在のプランの手順: \(step.title)"
        }
    }
}
