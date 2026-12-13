import Foundation
import Testing
@testable import SakuraAgent

struct GettingStartedHintTests {
    @Test func autoModeTellsThePersonToStartTypingOrUseTheDropdown() {
        let text = GettingStartedHintView.startText(isAutoModeEnabled: true, mode: .websiteHelper)
        #expect(text.localizedCaseInsensitiveContains("start typing"))
        #expect(text.contains("dropdown"))
    }

    @Test func aChosenModeShowsItsOwnStartingInstructions() {
        for mode in AssistantMode.allCases {
            #expect(GettingStartedHintView.startText(isAutoModeEnabled: false, mode: mode) == mode.howToStart)
            #expect(!mode.howToStart.isEmpty)
        }
    }

    @Test func theWebsiteBuilderExplainsUploadingInstructionsOrDescribingTheSite() {
        let text = AssistantMode.websiteHelper.howToStart
        #expect(text.contains("upload"))
        #expect(text.contains("description"))
    }

    @Test func theMicrophoneLineNamesTheButton() {
        #expect(GettingStartedHintView.microphoneText.contains(GettingStartedHintView.iconToken))
        #expect(GettingStartedHintView.microphoneText.contains("microphone"))
    }

    @Test func modesWithAButtonPointAtItAndOthersDoNot() {
        #expect(AssistantMode.websiteHelper.howToStartButtonSymbol == "list.bullet.clipboard")
        #expect(AssistantMode.websiteHelper.howToStart.contains(GettingStartedHintView.iconToken))
        #expect(AssistantMode.homeworkHelper.howToStartButtonSymbol == "doc.viewfinder")
        #expect(AssistantMode.homeworkHelper.howToStart.contains(GettingStartedHintView.iconToken))
        #expect(AssistantMode.generalHelper.howToStartButtonSymbol == nil)
        #expect(!AssistantMode.generalHelper.howToStart.contains(GettingStartedHintView.iconToken))
    }

    @Test func theHistoryLineMentionsTheHistoryButton() {
        #expect(GettingStartedHintView.historyText.contains(GettingStartedHintView.iconToken))
        #expect(GettingStartedHintView.historyText.contains("earlier chat"))
    }

    @Test func theLanguageNoteNamesEveryChoice() {
        #expect(GettingStartedHintView.languageText.contains("Auto"))
        #expect(GettingStartedHintView.languageText.contains("日本語"))
        #expect(GettingStartedHintView.languageText.contains("English"))
    }
}
