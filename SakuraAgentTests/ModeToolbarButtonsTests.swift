import Testing
@testable import SakuraAgent

struct ModeToolbarButtonsTests {
    private func buttons(_ mode: AssistantMode, custom: Bool = false) -> ModeToolbarButtons {
        ModeToolbarButtons(mode: mode, isCustomModeActive: custom)
    }

    @Test func generalHelperGetsThePagePointerAndTheDocumentFoldersOnly() {
        let general = buttons(.generalHelper)
        #expect(general.pagePointer && general.documentFolders)
        #expect(!general.websiteHelper && !general.homework)
    }

    @Test func websiteHelperGetsItsOwnButtonsAndThePagePointer() {
        let website = buttons(.websiteHelper)
        #expect(website.websiteHelper && website.pagePointer)
        #expect(!website.homework && !website.documentFolders)
    }

    @Test func homeworkHelperGetsOnlyTheHomeworkButtons() {
        let homework = buttons(.homeworkHelper)
        #expect(homework.homework)
        #expect(!homework.websiteHelper && !homework.pagePointer && !homework.documentFolders)
    }

    @Test func aCustomModeGetsNoModeButtonsEvenWhenItsBuiltInModeIsStillRecorded() {
        // Auto resolving to a custom mode leaves the last built-in mode (say Website Helper) recorded.
        for mode in AssistantMode.allCases {
            let custom = buttons(mode, custom: true)
            #expect(custom == ModeToolbarButtons(mode: .generalHelper, isCustomModeActive: true))
            #expect(!custom.websiteHelper && !custom.pagePointer && !custom.homework && !custom.documentFolders)
        }
    }

    @Test func movingBetweenModesSwapsTheButtonSets() {
        #expect(buttons(.websiteHelper) != buttons(.generalHelper))
        #expect(buttons(.generalHelper) != buttons(.homeworkHelper))
        #expect(buttons(.homeworkHelper) != buttons(.websiteHelper))
    }
}
