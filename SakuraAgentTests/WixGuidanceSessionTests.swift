import Testing
@testable import SakuraAgent

struct WixGuidanceSessionTests {
    @Test func promptWithoutAnActiveStepHasNoStepLine() {
        let prompt = WixGuidanceSession.systemPrompt(language: .english, activeStep: nil)
        #expect(!prompt.contains("Current plan step"))
    }

    @Test func promptWithAnActiveStepMentionsItsTitle() {
        let step = WebsitePlanStep(id: "step-0", title: "Add your About page")
        let prompt = WixGuidanceSession.systemPrompt(language: .english, activeStep: step)
        #expect(prompt.contains("Add your About page"))
    }

    @Test func japanesePromptWithAnActiveStepMentionsItsTitle() {
        let step = WebsitePlanStep(id: "step-0", title: "Aboutページを追加する")
        let prompt = WixGuidanceSession.systemPrompt(language: .japanese, activeStep: step)
        #expect(prompt.contains("Aboutページを追加する"))
    }

    @Test func webSearchGuidanceIsOmittedByDefault() {
        let prompt = WixGuidanceSession.systemPrompt(language: .english, activeStep: nil)
        #expect(!prompt.contains("untrusted"))
    }

    @Test func webSearchGuidanceIsIncludedWhenRequested() {
        let prompt = WixGuidanceSession.systemPrompt(language: .english, activeStep: nil, includeWebSearchGuidance: true)
        #expect(prompt.contains(SearchResultSanitizer.systemPromptInstruction(language: .english)))
    }

    @Test func kanjiRestrictionIsIncludedWhenAGradeLevelIsSet() {
        let prompt = WixGuidanceSession.systemPrompt(language: .japanese, activeStep: nil, kanjiGradeLevel: .grade4)
        #expect(prompt.contains(KanjiGradeLevel.grade4.systemPromptInstruction()!))
    }
}
