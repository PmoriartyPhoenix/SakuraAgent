import Foundation
import Testing
@testable import SakuraAgent

struct DeterministicToolRouterTests {
    private let triggers = ChatTrigger.builtIns

    @Test func statusCheckPhraseRoutesToItsToolWithNoText() throws {
        let directive = try #require(DeterministicToolRouter.directive(for: "status check", triggers: triggers))
        #expect(directive.toolName == "run_status_check")
        #expect(directive.text == nil)
        #expect(directive.userPromptSuffix.contains("`run_status_check`"))
        #expect(directive.userPromptSuffix.contains("takes no arguments"))
    }

    @Test func translationWithTextPassesTheTextToTheTool() throws {
        let directive = try #require(DeterministicToolRouter.directive(for: "translate to japanese: good morning", triggers: triggers))
        #expect(directive.toolName == "translate_to_japanese")
        #expect(directive.text == "good morning")
        #expect(directive.userPromptSuffix.contains("with the text \"good morning\""))
    }

    @Test func wholePhraseTranslationWorksOnThePreviousReply() throws {
        let directive = try #require(DeterministicToolRouter.directive(for: "translate to english", triggers: triggers))
        #expect(directive.toolName == "translate_to_english")
        #expect(directive.text == nil)
        #expect(directive.userPromptSuffix.contains("previous reply"))
    }

    @Test func kanjiLookupAndStatusResultsRoute() throws {
        #expect(try #require(DeterministicToolRouter.directive(for: "kanji for: freedom", triggers: triggers)).toolName == "look_up_kanji")
        #expect(try #require(DeterministicToolRouter.directive(for: "status check results", triggers: triggers)).toolName == "show_status_check_results")
    }

    @Test func statusChecksIgnoreTrailingText() throws {
        let directive = try #require(DeterministicToolRouter.directive(for: "status check: please", triggers: triggers))
        #expect(directive.text == nil)
    }

    @Test func ordinaryQuestionsAreNotCommands() {
        #expect(DeterministicToolRouter.directive(for: "what is the status of the project?", triggers: triggers) == nil)
        #expect(DeterministicToolRouter.directive(for: "", triggers: triggers) == nil)
    }

    @Test func theThinkingNoteNamesTheTriggerAndTheTool() throws {
        let directive = try #require(DeterministicToolRouter.directive(for: "status check", triggers: triggers))
        #expect(directive.thinkingNote.text == "Found a trigger: \(ChatTrigger.statusCheck.action.summary) — using the run_status_check tool")
        #expect(directive.thinkingNote.kind == .status)
    }

    @Test func everyBuiltInHasADistinctToolName() {
        let names = ChatTrigger.builtIns.map(\.toolName)
        #expect(Set(names).count == names.count)
        #expect(ChatTrigger.statusCheck.toolTakesText == false)
        #expect(ChatTrigger.translateToJapanese.toolTakesText)
    }

    @Test func statusCheckTextForTheModelListsEveryStepThenTheVerdict() {
        let steps = [
            StatusCheckStep(title: "Local server (Ollama)", outcome: .ok, detail: "Reachable on this Mac"),
            StatusCheckStep(title: "Internet connection", outcome: .failed, detail: "No connection"),
        ]
        let text = StatusCheckRunner.modelText(for: steps)
        #expect(text.contains("✓ Reachable on this Mac — Local server (Ollama)"))
        #expect(text.contains("✗ No connection — Internet connection"))
        #expect(text.hasSuffix(StatusCheckRunner.summary(of: steps).text))
    }

    @Test func theChatActivityStepIsSkippedWhenTheModelRunsTheCheckItself() async {
        struct Probe: StatusCheckProbing {
            func installedLocalModels() async -> [String]? { ["m"] }
            func loadedLocalModels() async -> [String]? { [] }
            func cloudModelCount(for service: ConnectorService) async throws -> Int { 1 }
            func isInternetReachable() async -> Bool { true }
            func searchEngineResponds() async -> Bool { true }
        }
        let steps = await StatusCheckRunner(probe: Probe()).run(
            includesChatActivityStep: false, isChatBusy: false, cloudServices: [], isWebSearchAllowedInMode: true
        ) { _ in }
        #expect(!steps.contains { $0.title.contains("activity") })
        #expect(steps.count == 6)
    }

    @MainActor
    @Test func statusHistoryStartsEmptyAndKeepsTheLastCheck() {
        let history = StatusCheckHistory()
        #expect(history.lastSteps == nil)
        history.lastSteps = [StatusCheckStep(title: "a", outcome: .ok, detail: "")]
        #expect(history.lastSteps?.count == 1)
    }
}

struct AddChatTriggerSheetTests {
    @Test func savingNeedsBothAPhraseAndAPrompt() {
        #expect(AddChatTriggerSheetView.canSave(triggerPhrase: "formal", prompt: "Make it polite."))
        #expect(!AddChatTriggerSheetView.canSave(triggerPhrase: "  ", prompt: "Make it polite."))
        #expect(!AddChatTriggerSheetView.canSave(triggerPhrase: "formal", prompt: "\n"))
    }

    @Test func theTriggerKeepsThePhraseAndPromptAndNamesItselfAfterThePhrase() {
        let trigger = AddChatTriggerSheetView.makeTrigger(triggerPhrase: " formal ", prompt: " Make it polite. ", displayName: "")
        #expect(trigger.phrases == ["formal"])
        #expect(trigger.action.instruction == "Make it polite.")
        #expect(trigger.action.summary == "formal")
        #expect(trigger.kind == .custom && !trigger.isBuiltIn)

        let named = AddChatTriggerSheetView.makeTrigger(triggerPhrase: "formal", prompt: "Make it polite.", displayName: "Make formal")
        #expect(named.action.summary == "Make formal")
    }

    @Test func aCustomTriggerIsAPromptShortcutNotATool() throws {
        let trigger = AddChatTriggerSheetView.makeTrigger(triggerPhrase: "formal", prompt: "Make this polite:", displayName: "")
        let all = ChatTrigger.builtIns + [trigger]
        #expect(DeterministicToolRouter.directive(for: "formal: hey dude", triggers: all) == nil)
        #expect(CustomTriggerExpander.expansion(for: "formal", triggers: all) == "Make this polite:")
        #expect(CustomTriggerExpander.expansion(for: "formal: hey dude", triggers: all) == "Make this polite:\n\nhey dude")
    }

    @Test func thePlaceholderMarksWhereTheTypedTextGoes() {
        let trigger = AddChatTriggerSheetView.makeTrigger(triggerPhrase: "tl;dr", prompt: "Summarize in one line: {text} Keep it neutral.", displayName: "")
        #expect(CustomTriggerExpander.expansion(for: "tl;dr: a long story", triggers: [trigger]) == "Summarize in one line: a long story Keep it neutral.")
        // With no text, the placeholder is dropped rather than sent literally.
        #expect(CustomTriggerExpander.expansion(for: "tl;dr", triggers: [trigger]) == "Summarize in one line:  Keep it neutral.")
    }

    @Test func builtInsAndOrdinaryMessagesAreNeverExpanded() {
        let trigger = AddChatTriggerSheetView.makeTrigger(triggerPhrase: "formal", prompt: "Make this polite:", displayName: "")
        #expect(CustomTriggerExpander.expansion(for: "status check", triggers: ChatTrigger.builtIns + [trigger]) == nil)
        #expect(CustomTriggerExpander.expansion(for: "is this formal?", triggers: [trigger]) == nil)
    }
}
