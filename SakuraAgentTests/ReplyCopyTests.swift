import Testing
import Foundation
@testable import SakuraAgent

struct GuidePromptBehaviorTests {
    private let note = AttachedDocumentToolSource.systemPromptNote(
        for: [AttachedDocument(fileName: "roadmap.md", text: "x")],
        purpose: .howToGuide
    ) ?? ""

    @Test func theFirstStepIsGettingToTheEditorUsingASearchForItsLoginPage() {
        #expect(note.contains("Step 1 is always where to work"))
        #expect(note.contains("call it to find that editor's official login or start page"))
        #expect(note.contains("Include it as the first"))
    }

    @Test func aGuideThatNamesWixGetsSearchFirstAndTheStoredLoginAddressAsTheFallback() throws {
        let wixNote = try #require(AttachedDocumentToolSource.systemPromptNote(
            for: [AttachedDocument(fileName: "roadmap.md", text: "Build the site inside the Wix Editor. Add the Wix Members app.")],
            purpose: .howToGuide
        ))
        #expect(wixNote.contains("call search_web for \"Wix login\""))
        #expect(wixNote.contains("[Wix login](https://users.wix.com/signin)"))
        #expect(wixNote.contains("Never assume they are already signed in"))
    }

    @Test func theEditorIsTheOneTheGuideNamesMost() {
        let squarespace = WebsiteEditorCatalog.detect(in: ["Squarespace, Squarespace, and once Wix"])
        #expect(squarespace?.name == "Squarespace")
        #expect(WebsiteEditorCatalog.detect(in: ["Wix and Weebly equally"])?.name == "Wix")
        #expect(WebsiteEditorCatalog.detect(in: ["No builder named here"]) == nil)
    }

    @Test func everyStoredLoginAddressIsHttps() {
        for editor in WebsiteEditorCatalog.editors {
            #expect(editor.loginURL.scheme == "https")
            #expect(!editor.keywords.isEmpty)
        }
    }

    @Test func aStepIsNeverJustRestatedAndCreativeStepsStartWithQuestions() {
        #expect(note.contains("is never enough on its own"))
        #expect(note.contains("first ask one or two short questions"))
    }

    @Test func pasteableTextGoesInItsOwnCodeBlockForTheCopyButton() {
        #expect(note.contains("own fenced code block"))
        #expect(WixGuidanceSession.systemPrompt(language: .english, activeStep: nil).contains("fenced code block"))
        #expect(WixGuidanceSession.systemPrompt(language: .japanese, activeStep: nil).contains("コードブロック"))
    }
}

struct ReplyCopyTests {
    @Test func markdownSymbolsAreDroppedButTheWordsStay() {
        let copied = AssistantReplyCopy.displayedText(fromMarkdown: "## Step 1\n\nOpen the **Wix** login page.")
        #expect(copied.contains("Step 1"))
        #expect(copied.contains("Open the Wix login page."))
        #expect(!copied.contains("**"))
        #expect(!copied.contains("##"))
    }

    @Test func listsKeepTheirNumbersAndBullets() {
        let copied = AssistantReplyCopy.displayedText(fromMarkdown: "1. Click Pages\n2. Click Add Page\n\n- Blank\n- Template")
        #expect(copied.contains("1. Click Pages"))
        #expect(copied.contains("2. Click Add Page"))
        #expect(copied.contains("Blank"))
        #expect(copied.contains("Template"))
    }

    @Test func aCodeBlocksTextIsCopiedAsWritten() {
        let prompt = "Write friendly copy for a unicycle club homepage."
        let copied = AssistantReplyCopy.displayedText(fromMarkdown: "Paste this into the Wix AI text creator:\n\n```\n\(prompt)\n```")
        #expect(copied.contains(prompt))
        #expect(!copied.contains("```"))
    }

    @Test func italicsInlineCodeAndStarBulletsAreTidied() {
        let copied = AssistantReplyCopy.displayedText(fromMarkdown: "* Click *Pages* then `Add Page`\n* Use ~~old~~ new")
        #expect(copied == "- Click Pages then Add Page\n- Use old new")
    }

    @Test func underscoresInsideWordsAndAddressesAreLeftAlone() {
        let copied = AssistantReplyCopy.displayedText(fromMarkdown: "Use the member_directory page at https://example.com/my_page_here today.")
        #expect(copied == "Use the member_directory page at https://example.com/my_page_here today.")
    }

    @Test func aLinkWhoseTextIsItsAddressIsNotDoubled() {
        #expect(AssistantReplyCopy.displayedText(fromMarkdown: "[https://wix.com](https://wix.com)") == "https://wix.com")
    }

    @Test func aLinkKeepsItsAddressSoTheLoginPageIsNotLost() {
        let copied = AssistantReplyCopy.displayedText(fromMarkdown: "Open [the Wix login page](https://users.wix.com/signin) first.")
        #expect(copied.contains("the Wix login page"))
        #expect(copied.contains("https://users.wix.com/signin"))
    }
}
