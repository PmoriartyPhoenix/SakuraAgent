import Testing
import Foundation
@testable import SakuraAgent

/// Phase 9's router evaluation set: at least 40 labeled English/Japanese
/// questions with an expected model (or an acceptable set, where the
/// bundled `ModelCapabilityCatalog` genuinely ties two or more models on
/// strength — see below), run against the *real* router model on this
/// machine's Ollama install, requiring at least 90% agreement (moved from
/// Phase 2 — needs a real Ollama install, not mockable).
///
/// **Opt-in, skipped in CI**: gated on the `SAKURA_AGENT_RUN_LIVE_OLLAMA_TESTS`
/// environment variable so the normal fast test suite (fakes only) never
/// depends on a real Ollama server being up. Run explicitly with:
/// `SAKURA_AGENT_RUN_LIVE_OLLAMA_TESTS=1 xcodebuild test -only-testing:SakuraAgentTests/LocalModelRouterLiveEvaluationTests ...`
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SAKURA_AGENT_RUN_LIVE_OLLAMA_TESTS"] != nil))
struct LocalModelRouterLiveEvaluationTests {
    /// One labeled question: the router is "correct" if its decision lands
    /// in `acceptableModelNames`. Several categories genuinely tie two or
    /// more installed models on strength in the bundled catalog (for
    /// example `code` is shared by three models, `reasoning` by two) — the
    /// set reflects that rather than forcing one arbitrary winner.
    struct LabeledQuestion {
        let question: String
        let mode: String
        let language: String
        let acceptableModelNames: Set<String>
    }

    private static let generalModels: Set<String> = ["qwen3:8b", "qwen3:4b", "qwen3.6:27b"]
    private static let reasoningModels: Set<String> = ["deepseek-r1:8b", "qwen3.6:27b"]
    private static let codeModels: Set<String> = ["qwen2.5-coder:7b", "deepseek-coder:6.7b", "qwen2.5-coder:1.5b"]
    /// For trivial/ambiguous inputs with no strong domain signal — any
    /// model is a reasonable answer, so this only fails if the router
    /// returns something not even installed (handled separately by
    /// `route`'s own fallback logic, not expected here).
    private static let anyModel: Set<String> = generalModels.union(reasoningModels).union(codeModels).union(["llama3.2:1b"])

    private static let evaluationSet: [LabeledQuestion] = [
        // General / everyday computer tasks (English)
        LabeledQuestion(question: "What's a good way to organize my email inbox?", mode: "general", language: "en", acceptableModelNames: generalModels),
        LabeledQuestion(question: "How do I take a screenshot on my Mac?", mode: "general", language: "en", acceptableModelNames: generalModels),
        LabeledQuestion(question: "How can I free up disk space on macOS?", mode: "general", language: "en", acceptableModelNames: generalModels),
        LabeledQuestion(question: "What's the difference between Wi-Fi and Bluetooth?", mode: "general", language: "en", acceptableModelNames: generalModels),
        LabeledQuestion(question: "How do I set up a printer on my computer?", mode: "general", language: "en", acceptableModelNames: generalModels),
        // General / everyday computer tasks (Japanese)
        LabeledQuestion(question: "おすすめのメールの整理方法は何ですか?", mode: "general", language: "ja", acceptableModelNames: generalModels),
        LabeledQuestion(question: "Macでスクリーンショットを撮る方法を教えてください。", mode: "general", language: "ja", acceptableModelNames: generalModels),
        LabeledQuestion(question: "パソコンのディスク容量を増やすにはどうすればいいですか?", mode: "general", language: "ja", acceptableModelNames: generalModels),
        // Math / reasoning (English)
        LabeledQuestion(question: "What is the derivative of x^3 + 2x with respect to x?", mode: "homework", language: "en", acceptableModelNames: reasoningModels),
        LabeledQuestion(question: "If a train leaves at 3pm going 60mph and another leaves at 4pm going 80mph on the same track, when does the second catch the first?", mode: "homework", language: "en", acceptableModelNames: reasoningModels),
        LabeledQuestion(question: "Prove that the square root of 2 is irrational.", mode: "homework", language: "en", acceptableModelNames: reasoningModels),
        LabeledQuestion(question: "Solve for x: 3x - 7 = 2x + 5.", mode: "homework", language: "en", acceptableModelNames: reasoningModels),
        // Math / reasoning (Japanese)
        LabeledQuestion(question: "x^3 + 2x の導関数を求めてください。", mode: "homework", language: "ja", acceptableModelNames: reasoningModels),
        LabeledQuestion(question: "3x - 7 = 2x + 5 を解いてください。", mode: "homework", language: "ja", acceptableModelNames: reasoningModels),
        // Code (English)
        LabeledQuestion(question: "Write a Swift function that reverses a string.", mode: "general", language: "en", acceptableModelNames: codeModels),
        LabeledQuestion(question: "How do I fix a merge conflict in git?", mode: "general", language: "en", acceptableModelNames: codeModels),
        LabeledQuestion(question: "Write a Python function to check if a number is prime.", mode: "general", language: "en", acceptableModelNames: codeModels),
        LabeledQuestion(question: "What's the difference between a Swift struct and a class?", mode: "general", language: "en", acceptableModelNames: codeModels),
        LabeledQuestion(question: "Debug this: for i in range(10) print(i) — it's throwing a syntax error.", mode: "general", language: "en", acceptableModelNames: codeModels),
        // Code (Japanese)
        LabeledQuestion(question: "文字列を反転するSwiftの関数を書いてください。", mode: "general", language: "ja", acceptableModelNames: codeModels),
        LabeledQuestion(question: "gitのマージコンフリクトを解決する方法を教えてください。", mode: "general", language: "ja", acceptableModelNames: codeModels),
        // Wix tasks (English)
        LabeledQuestion(question: "How do I add a new page to my Wix website?", mode: "website", language: "en", acceptableModelNames: generalModels),
        LabeledQuestion(question: "How do I change the fonts on my Wix site?", mode: "website", language: "en", acceptableModelNames: generalModels),
        LabeledQuestion(question: "How do I connect a custom domain to my Wix site?", mode: "website", language: "en", acceptableModelNames: generalModels),
        LabeledQuestion(question: "How do I add a contact form to my Wix page?", mode: "website", language: "en", acceptableModelNames: generalModels),
        // Wix tasks (Japanese)
        LabeledQuestion(question: "Wixのサイトに新しいページを追加する方法は?", mode: "website", language: "ja", acceptableModelNames: generalModels),
        LabeledQuestion(question: "Wixサイトの独自ドメインを設定するにはどうすればいいですか?", mode: "website", language: "ja", acceptableModelNames: generalModels),
        // Homework, explanation-style, not pure math (English)
        LabeledQuestion(question: "Explain how photosynthesis works.", mode: "homework", language: "en", acceptableModelNames: generalModels.union(reasoningModels)),
        LabeledQuestion(question: "What caused World War I?", mode: "homework", language: "en", acceptableModelNames: generalModels.union(reasoningModels)),
        LabeledQuestion(question: "Explain the water cycle in simple terms.", mode: "homework", language: "en", acceptableModelNames: generalModels.union(reasoningModels)),
        // Homework, explanation-style (Japanese)
        LabeledQuestion(question: "光合成のしくみを説明してください。", mode: "homework", language: "ja", acceptableModelNames: generalModels.union(reasoningModels)),
        LabeledQuestion(question: "水の循環をわかりやすく説明してください。", mode: "homework", language: "ja", acceptableModelNames: generalModels.union(reasoningModels)),
        // Very short (English + Japanese) — trivial, no strong domain signal
        LabeledQuestion(question: "hi there", mode: "general", language: "en", acceptableModelNames: anyModel),
        LabeledQuestion(question: "thanks!", mode: "general", language: "en", acceptableModelNames: anyModel),
        LabeledQuestion(question: "こんにちは", mode: "general", language: "ja", acceptableModelNames: anyModel),
        LabeledQuestion(question: "ありがとう", mode: "general", language: "ja", acceptableModelNames: anyModel),
        // Very long (English) — heavy, multi-part, should skew toward reasoning/heavy models
        LabeledQuestion(
            question: """
            I'm trying to plan a multi-step home automation project: I want to set up three \
            smart plugs, a motion sensor, and a smart thermostat, all coordinated so that the \
            thermostat adjusts based on which rooms have motion, the plugs turn off lights in \
            empty rooms after ten minutes, and everything still works if my Wi-Fi briefly drops. \
            Walk me through how to design the automation logic step by step, including how to \
            handle the Wi-Fi-drop edge case without the plugs getting stuck on.
            """,
            mode: "general",
            language: "en",
            acceptableModelNames: generalModels.union(reasoningModels)
        ),
        // Very long (Japanese)
        LabeledQuestion(
            question: """
            スマートプラグを3つ、モーションセンサー、スマートサーモスタットを組み合わせて、\
            どの部屋に動きがあるかに応じてサーモスタットが調整され、動きのない部屋は10分後に\
            プラグが電気を消し、Wi-Fiが一時的に切れても正しく動作するような、複数手順のホーム\
            オートメーションを計画しています。Wi-Fiが切れた場合にプラグがオンのまま固まらない\
            ようにする方法も含めて、自動化のロジックを段階的に説明してください。
            """,
            mode: "general",
            language: "ja",
            acceptableModelNames: generalModels.union(reasoningModels)
        ),
        // Mixed language (English + Japanese in the same question)
        LabeledQuestion(question: "This question is 半分日本語です — what is 12 * 8?", mode: "general", language: "en", acceptableModelNames: anyModel),
        LabeledQuestion(question: "Quick question in 日本語と英語: how do I say 'thank you' politely?", mode: "general", language: "en", acceptableModelNames: anyModel),
        // A few more to comfortably clear 40 with good category spread
        LabeledQuestion(question: "How do I back up my iPhone to my Mac?", mode: "general", language: "en", acceptableModelNames: generalModels),
        LabeledQuestion(question: "Write a SQL query to find duplicate emails in a users table.", mode: "general", language: "en", acceptableModelNames: codeModels),
    ]

    @Test func routerAgreesWithExpectedModelAtLeastNinetyPercentOfTheTime() async throws {
        #expect(Self.evaluationSet.count >= 40, "Evaluation set must have at least 40 labeled questions.")

        let catalog = try ModelCapabilityCatalogLoader.load()
        let router = LocalModelRouter(catalog: catalog)
        let health = await OllamaServiceHealthChecker().checkHealth()
        guard case .reachable(let installedModelNames) = health else {
            Issue.record("Ollama is not reachable — this live evaluation needs a real local Ollama install.")
            return
        }

        var correctCount = 0
        var mismatches: [String] = []

        for labeled in Self.evaluationSet {
            let decision = await router.route(
                question: labeled.question,
                mode: labeled.mode,
                language: labeled.language,
                installedModelNames: installedModelNames,
                fallbackModelName: "qwen3:8b"
            )
            if labeled.acceptableModelNames.contains(decision.modelName) {
                correctCount += 1
            } else {
                mismatches.append("\"\(labeled.question.prefix(40))...\" -> got \(decision.modelName), wanted one of \(labeled.acceptableModelNames)")
            }
        }

        let agreementRate = Double(correctCount) / Double(Self.evaluationSet.count)
        if agreementRate < 0.9 {
            Issue.record("Router agreement \(Int(agreementRate * 100))% is below the 90% gate. Mismatches:\n\(mismatches.joined(separator: "\n"))")
        }
        #expect(agreementRate >= 0.9)
    }
}
