import Testing
import Foundation
@testable import SakuraAgent

struct StepGuidanceGeneratorTests {
    private let step = WebsitePlanStep(id: "step-0", title: "Add your About page")

    private func makeCache() -> ChecklistGuidanceCacheStore {
        let suiteName = "SakuraAgentTests.StepGuidanceGeneratorTests.\(UUID().uuidString)"
        return ChecklistGuidanceCacheStore(defaults: UserDefaults(suiteName: suiteName)!)
    }

    @Test func validReplyIsParsedIntoGuidance() async {
        let client = FakeStepGuidanceInferenceClient(behavior: .reply(#"{"help_text":"Click Add Page","suggested_prompts":["Explain this step","I'm stuck"]}"#))
        let generator = StepGuidanceGenerator(client: client, cache: makeCache())

        let guidance = await generator.guidance(for: step, sectionTitle: "About", planID: "p1", language: .english)

        #expect(guidance.helpText == "Click Add Page")
        #expect(guidance.suggestedPrompts == ["Explain this step", "I'm stuck"])
    }

    @Test func invalidJSONFallsBackToTheStepsOwnTitle() async {
        let client = FakeStepGuidanceInferenceClient(behavior: .reply("not json"))
        let generator = StepGuidanceGenerator(client: client, cache: makeCache())

        let guidance = await generator.guidance(for: step, sectionTitle: "About", planID: "p1", language: .english)

        #expect(guidance.helpText == step.title)
        #expect(guidance.suggestedPrompts.isEmpty)
    }

    @Test func requestFailureFallsBackToTheStepsOwnTitle() async {
        let client = FakeStepGuidanceInferenceClient(behavior: .fail)
        let generator = StepGuidanceGenerator(client: client, cache: makeCache())

        let guidance = await generator.guidance(for: step, sectionTitle: "About", planID: "p1", language: .english)

        #expect(guidance.helpText == step.title)
    }

    @Test func emptyHelpTextFallsBackToTheStepsOwnTitle() async {
        let client = FakeStepGuidanceInferenceClient(behavior: .reply(#"{"help_text":"","suggested_prompts":[]}"#))
        let generator = StepGuidanceGenerator(client: client, cache: makeCache())

        let guidance = await generator.guidance(for: step, sectionTitle: "About", planID: "p1", language: .english)

        #expect(guidance.helpText == step.title)
    }

    @Test func resultIsCachedSoASecondCallDoesNotHitTheClientAgain() async {
        let cache = makeCache()
        let client = FakeStepGuidanceInferenceClient(behavior: .reply(#"{"help_text":"Click Add Page","suggested_prompts":[]}"#))
        let generator = StepGuidanceGenerator(client: client, cache: cache)

        _ = await generator.guidance(for: step, sectionTitle: "About", planID: "p1", language: .english)
        #expect(cache.cachedGuidance(planID: "p1", stepID: step.id, language: .english)?.helpText == "Click Add Page")

        // A second generator using a client that would fail if called proves
        // the first call's result was served from the cache, not regenerated.
        let failingClient = FakeStepGuidanceInferenceClient(behavior: .fail)
        let secondGenerator = StepGuidanceGenerator(client: failingClient, cache: cache)
        let guidance = await secondGenerator.guidance(for: step, sectionTitle: "About", planID: "p1", language: .english)

        #expect(guidance.helpText == "Click Add Page")
    }

    @Test func switchingLanguageRegeneratesRatherThanReusingTheOtherLanguagesCache() async {
        let cache = makeCache()
        let englishClient = FakeStepGuidanceInferenceClient(behavior: .reply(#"{"help_text":"Click Add Page","suggested_prompts":[]}"#))
        _ = await StepGuidanceGenerator(client: englishClient, cache: cache).guidance(for: step, sectionTitle: "About", planID: "p1", language: .english)

        let japaneseClient = FakeStepGuidanceInferenceClient(behavior: .reply(#"{"help_text":"ページを追加をクリック","suggested_prompts":[]}"#))
        let guidance = await StepGuidanceGenerator(client: japaneseClient, cache: cache).guidance(for: step, sectionTitle: "About", planID: "p1", language: .japanese)

        #expect(guidance.helpText == "ページを追加をクリック")
    }
}
