import Testing
@testable import SakuraAgent

struct GeneralHelperSessionTests {
    @Test func promptMentionsConfirmingBeforeRiskySteps() {
        let prompt = GeneralHelperSession.systemPrompt(language: .english, macOSVersionDescription: "Version 27.0")
        #expect(prompt.contains("confirm"))
        #expect(prompt.contains("Terminal"))
    }

    @Test func promptIncludesTheSuppliedMacOSVersion() {
        let prompt = GeneralHelperSession.systemPrompt(language: .english, macOSVersionDescription: "Version 27.0 (Build 99A100)")
        #expect(prompt.contains("Version 27.0 (Build 99A100)"))
    }

    @Test func japanesePromptIncludesTheSuppliedMacOSVersion() {
        let prompt = GeneralHelperSession.systemPrompt(language: .japanese, macOSVersionDescription: "Version 27.0")
        #expect(prompt.contains("Version 27.0"))
    }
}
