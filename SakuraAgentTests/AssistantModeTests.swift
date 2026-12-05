import Testing
@testable import SakuraAgent

struct AssistantModeTests {
    @Test func defaultModelNameIsQwen3ForEveryMode() {
        for mode in AssistantMode.allCases {
            #expect(mode.defaultModelName == "qwen3:8b")
        }
    }

    @Test func onlyGeneralAndWebsiteHelperDefaultWebSearchOn() {
        #expect(AssistantMode.generalHelper.isWebSearchEnabledByDefault)
        #expect(AssistantMode.websiteHelper.isWebSearchEnabledByDefault)
        #expect(!AssistantMode.homeworkHelper.isWebSearchEnabledByDefault)
    }

    @Test func allowedToolsMatchEachModesNeeds() {
        #expect(AssistantMode.websiteHelper.allowedTools == [.openWebPage, .pointAtPage, .importPlanDocument])
        #expect(AssistantMode.generalHelper.allowedTools == [.openWebPage, .searchWeb, .pointAtPage, .searchDocuments])
        #expect(AssistantMode.homeworkHelper.allowedTools == [])
    }

    @Test func onlyWebsiteHelperHasAWebSearchSiteRestriction() {
        #expect(AssistantMode.websiteHelper.webSearchSiteRestriction == "wix.com")
        #expect(AssistantMode.generalHelper.webSearchSiteRestriction == nil)
        #expect(AssistantMode.homeworkHelper.webSearchSiteRestriction == nil)
    }

    @Test func websiteHelperSystemPromptMentionsWix() {
        let prompt = AssistantMode.websiteHelper.systemPrompt(language: .english)
        #expect(prompt.contains("Wix"))
    }

    @Test func generalHelperSystemPromptMentionsConfirmation() {
        let prompt = AssistantMode.generalHelper.systemPrompt(language: .english)
        #expect(prompt.contains("confirm"))
    }

    @Test func homeworkHelperSystemPromptNeverStatesFinalAnswer() {
        let prompt = AssistantMode.homeworkHelper.systemPrompt(language: .english)
        #expect(prompt.contains("never"))
    }

    @Test func japaneseSystemPromptsAreNotEnglish() {
        for mode in AssistantMode.allCases {
            let english = mode.systemPrompt(language: .english)
            let japanese = mode.systemPrompt(language: .japanese)
            #expect(english != japanese)
            #expect(!japanese.isEmpty)
        }
    }

    @Test func idMatchesRawValue() {
        #expect(AssistantMode.websiteHelper.id == "websiteHelper")
    }

    @Test func displayNameIsNonEmptyForEveryMode() {
        #expect(AssistantMode.websiteHelper.displayName == "Website Helper")
        #expect(AssistantMode.homeworkHelper.displayName == "Homework Helper")
        #expect(AssistantMode.generalHelper.displayName == "General Helper")
    }
}
