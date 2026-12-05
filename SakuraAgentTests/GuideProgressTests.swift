import Testing
import Foundation
import ManifoldKit
@testable import SakuraAgent

private func makeStore() -> WebsitePlanProgressStore {
    WebsitePlanProgressStore(defaults: UserDefaults(suiteName: "SakuraAgentTests.GuideProgress.\(UUID().uuidString)")!)
}

private func makePlan() -> WebsitePlan {
    WebsitePlan(
        id: "plan-1",
        fileName: "guide.md",
        importDate: Date(),
        sections: [
            WebsitePlanSection(id: "1", title: "Set up", steps: [
                WebsitePlanStep(id: "1.1", title: "Log in to Wix"),
                WebsitePlanStep(id: "1.2", title: "Pick a template"),
            ]),
            WebsitePlanSection(id: "2", title: "Content", steps: [
                WebsitePlanStep(id: "2.1", title: "Add an About page"),
            ]),
        ],
        currentStepID: nil
    )
}

// MARK: - Step status

struct WebsitePlanStatusTests {
    @Test func aFreshStepIsUpcoming() {
        let plan = makePlan()
        #expect(plan.steps(with: .notStarted).count == 3)
        #expect(plan.steps(with: .inProgress).isEmpty)
    }

    @Test func theCurrentStepAndAStartedStepAreInProgressAndDoneWinsOverBoth() {
        var plan = makePlan()
        plan.currentStepID = "1.1"
        plan.sections[0].steps[1].isStarted = true
        plan.sections[1].steps[0].isStarted = true
        plan.sections[1].steps[0].isComplete = true
        #expect(plan.steps(with: .inProgress).map(\.id) == ["1.1", "1.2"])
        #expect(plan.steps(with: .completed).map(\.id) == ["2.1"])
    }

    @Test func theNextUnfinishedStepWrapsAroundAndSkipsFinishedOnes() {
        var plan = makePlan()
        plan.sections[0].steps[1].isComplete = true
        #expect(plan.nextIncompleteStep(after: "1.1")?.id == "2.1")
        #expect(plan.nextIncompleteStep(after: "2.1")?.id == "1.1")
        plan.sections[0].steps[0].isComplete = true
        plan.sections[1].steps[0].isComplete = true
        #expect(plan.nextIncompleteStep(after: "2.1") == nil)
    }

    @Test func aStepIsFoundByIDThenTitleAndAmbiguousPartialsAreRejected() {
        let plan = makePlan()
        #expect(plan.step(matching: "2.1")?.id == "2.1")
        #expect(plan.step(matching: "pick a TEMPLATE")?.id == "1.2")
        #expect(plan.step(matching: "about")?.id == "2.1")
        #expect(plan.step(matching: "a")?.id == nil)
        #expect(plan.step(matching: "  ") == nil)
    }

    @Test func sectionProgressCountsFinishedSteps() {
        var plan = makePlan()
        plan.sections[0].steps[0].isComplete = true
        #expect(plan.sections[0].completedStepCount == 1)
        #expect(plan.sections[0].percentComplete == 0.5)
        #expect(WebsitePlanSection(id: "x", title: "Empty", steps: []).percentComplete == 0)
    }

    @Test func aPlanSavedBeforeStepsCouldBeStartedStillDecodes() throws {
        let json = #"{"id":"s","title":"T","isComplete":true}"#
        let step = try JSONDecoder().decode(WebsitePlanStep.self, from: Data(json.utf8))
        #expect(step.isComplete)
        #expect(step.isStarted == nil)
    }
}

// MARK: - Controller

@MainActor
struct GuideProgressControllerTests {
    @Test func startingAStepMakesItCurrentAndInProgress() {
        let controller = WebsitePlanProgressController(store: makeStore(), activePlan: makePlan())
        controller.startStep("1.2")
        #expect(controller.activePlan?.currentStepID == "1.2")
        #expect(controller.activePlan?.steps(with: .inProgress).map(\.id) == ["1.2"])
    }

    @Test func finishingTheCurrentStepMovesOnToTheNextOne() {
        let controller = WebsitePlanProgressController(store: makeStore(), activePlan: makePlan())
        controller.startStep("1.1")
        controller.completeStep("1.1")
        #expect(controller.activePlan?.steps(with: .completed).map(\.id) == ["1.1"])
        #expect(controller.activePlan?.currentStepID == "1.2")
    }

    @Test func finishingAStepThatIsNotCurrentLeavesTheCurrentStepAlone() {
        let controller = WebsitePlanProgressController(store: makeStore(), activePlan: makePlan())
        controller.startStep("1.1")
        controller.completeStep("2.1")
        #expect(controller.activePlan?.currentStepID == "1.1")
    }

    @Test func revisitingAFinishedStepReopensIt() {
        let controller = WebsitePlanProgressController(store: makeStore(), activePlan: makePlan())
        controller.completeStep("1.1")
        controller.startStep("1.1")
        #expect(controller.activePlan?.sections[0].steps[0].isComplete == false)
        #expect(controller.activePlan?.currentStepID == "1.1")
    }

    @Test func resettingAStepPutsItBackToUpcoming() {
        let controller = WebsitePlanProgressController(store: makeStore(), activePlan: makePlan())
        controller.startStep("1.1")
        controller.resetStep("1.1")
        #expect(controller.activePlan?.steps(with: .notStarted).count == 3)
        #expect(controller.activePlan?.currentStepID == nil)
    }

    @Test func progressIsSavedWithThePlan() {
        let store = makeStore()
        let controller = WebsitePlanProgressController(store: store)
        controller.setActivePlan(makePlan())
        controller.startStep("1.2")
        controller.completeStep("1.1")
        let saved = store.plan(id: "plan-1")
        #expect(saved?.sections[0].steps[0].isComplete == true)
        #expect(saved?.sections[0].steps[1].isStarted == true)
        #expect(saved?.currentStepID == "1.2")
    }

    @Test func anUnknownStepOrNoPlanChangesNothing() {
        let controller = WebsitePlanProgressController(store: makeStore(), activePlan: makePlan())
        controller.startStep("nope")
        #expect(controller.activePlan == makePlan().withNoImportDateChange(controller.activePlan))
        let empty = WebsitePlanProgressController(store: makeStore())
        empty.completeStep("1.1")
        #expect(empty.activePlan == nil)
    }
}

private extension WebsitePlan {
    /// `makePlan()` stamps a fresh import date; compare everything else.
    func withNoImportDateChange(_ other: WebsitePlan?) -> WebsitePlan {
        guard let other else { return self }
        return WebsitePlan(id: id, fileName: fileName, importDate: other.importDate, sections: sections, currentStepID: currentStepID)
    }
}

// MARK: - Outline and tools

struct GuideOutlineTests {
    @Test func anOutlineBecomesAPlanWithShortStableIDs() throws {
        let outline = try #require(GuideOutline.parse(#"""
        {"title":"My site","sections":[{"title":"Set up","steps":["Log in","Pick a template"]},{"title":"Content","steps":[{"title":"Add About"}]}]}
        """#))
        let plan = outline.makePlan(fileName: "fallback.md")
        #expect(plan.fileName == "fallback.md")
        #expect(plan.sections.map(\.id) == ["1", "2"])
        #expect(plan.allSteps.map(\.id) == ["1.1", "1.2", "2.1"])
        #expect(plan.allSteps.map(\.title) == ["Log in", "Pick a template", "Add About"])
        #expect(plan.currentStepID == nil)
        #expect(outline.title == "My site")
    }

    @Test func emptyOrMalformedOutlinesAreRejected() {
        #expect(GuideOutline.parse("not json") == nil)
        #expect(GuideOutline.parse(#"{"sections":[]}"#) == nil)
        #expect(GuideOutline.parse(#"{"sections":[{"title":"A","steps":[]}]}"#) == nil)
        #expect(GuideOutline.parse(#"{"sections":[{"title":" ","steps":["x"]}]}"#) == nil)
    }

    @Test func longListsAndTitlesAreTrimmedNotRejected() throws {
        let steps = (1...50).map { "\"step \($0)\"" }.joined(separator: ",")
        let longTitle = String(repeating: "x", count: 500)
        let outline = try #require(GuideOutline.parse("{\"sections\":[{\"title\":\"\(longTitle)\",\"steps\":[\(steps)]}]}"))
        #expect(outline.sections[0].steps.count == GuideOutline.maximumStepsPerSection)
        #expect(outline.sections[0].title.count == GuideOutline.maximumTitleLength)
    }
}

@MainActor
struct GuideProgressToolSourceTests {
    private func makeSource(controller: WebsitePlanProgressController?) -> GuideProgressToolSource {
        GuideProgressToolSource(controller: { controller }, defaultTitle: { "attached.pdf" })
    }

    private func call(_ source: GuideProgressToolSource, _ name: String, _ arguments: String) async throws -> ToolResult {
        try await source.resolve(toolName: name, arguments: arguments, session: ChatSession())
    }

    private let outlineJSON = #"{"sections":[{"title":"Set up","steps":["Log in","Pick a template"]}]}"#

    @Test func advertisesTheOutlineAndProgressTools() async {
        let definitions = await makeSource(controller: nil).toolDefinitions(for: ChatSession())
        #expect(definitions.map(\.name) == ["set_guide_outline", "update_guide_progress"])
    }

    @Test func settingTheOutlineFillsTheGuidePanelAndNamesItAfterTheAttachedFile() async throws {
        let controller = WebsitePlanProgressController(store: makeStore())
        let result = try await call(makeSource(controller: controller), "set_guide_outline", outlineJSON)
        #expect(controller.activePlan?.fileName == "attached.pdf")
        #expect(controller.activePlan?.totalStepCount == 2)
        #expect(result.content.contains("1.1 Log in [not started]"))
    }

    @Test func aSecondOutlineDoesNotWipeProgressUnlessAskedTo() async throws {
        let controller = WebsitePlanProgressController(store: makeStore())
        let source = makeSource(controller: controller)
        _ = try await call(source, "set_guide_outline", outlineJSON)
        controller.completeStep("1.1")

        let kept = try await call(source, "set_guide_outline", #"{"sections":[{"title":"New","steps":["a"]}]}"#)
        #expect(controller.activePlan?.totalStepCount == 2)
        #expect(kept.content.contains("already in the Guide panel"))

        _ = try await call(source, "set_guide_outline", #"{"replace":true,"sections":[{"title":"New","steps":["a"]}]}"#)
        #expect(controller.activePlan?.totalStepCount == 1)
    }

    @Test func updatingProgressMarksTheStepAndNamesTheNextOne() async throws {
        let controller = WebsitePlanProgressController(store: makeStore())
        let source = makeSource(controller: controller)
        _ = try await call(source, "set_guide_outline", outlineJSON)

        let started = try await call(source, "update_guide_progress", #"{"step":"1.1","status":"in_progress"}"#)
        #expect(controller.activePlan?.currentStepID == "1.1")
        #expect(started.content.contains("0 of 2"))

        let done = try await call(source, "update_guide_progress", #"{"step":"log in","status":"completed"}"#)
        #expect(controller.activePlan?.sections[0].steps[0].isComplete == true)
        #expect(done.content.contains("1 of 2"))
        #expect(done.content.contains("Next unfinished step: 1.2"))
    }

    @Test func updatingWithoutAGuideOrWithAnUnknownStepExplainsWhat_ToDo() async throws {
        let none = try await call(makeSource(controller: WebsitePlanProgressController(store: makeStore())), "update_guide_progress", #"{"step":"1.1","status":"completed"}"#)
        #expect(none.content.contains("set_guide_outline"))

        let controller = WebsitePlanProgressController(store: makeStore())
        let source = makeSource(controller: controller)
        _ = try await call(source, "set_guide_outline", outlineJSON)
        let unknown = try await call(source, "update_guide_progress", #"{"step":"zzz","status":"completed"}"#)
        #expect(unknown.content.contains("No single step matches"))
        let badStatus = try await call(source, "update_guide_progress", #"{"step":"1.1","status":"wat"}"#)
        #expect(badStatus.content.contains("Unknown status"))
    }

    @Test func badArgumentsAndUnknownToolsAreRejected() async throws {
        let source = makeSource(controller: WebsitePlanProgressController(store: makeStore()))
        #expect(try await call(source, "set_guide_outline", "{}").errorKind == .invalidArguments)
        #expect(try await call(source, "update_guide_progress", "{}").errorKind == .invalidArguments)
        #expect(try await call(source, "other", "{}").errorKind == .unknownTool)
    }
}

// MARK: - Level, prompt and navigation

struct WebsiteHelperLevelTests {
    @Test func theLevelDefaultsToBeginnerAndIsRemembered() {
        let defaults = UserDefaults(suiteName: "SakuraAgentTests.Level.\(UUID().uuidString)")!
        let store = WebsiteHelperLevelStore(defaults: defaults)
        #expect(store.level == .beginner)
        store.level = .advanced
        #expect(WebsiteHelperLevelStore(defaults: defaults).level == .advanced)
    }

    @Test func eachLevelHasItsOwnPromptInBothLanguages() {
        for language in [SupportedLanguage.english, .japanese] {
            let prompts = WebsiteHelperLevel.allCases.map { WixGuidanceSession.levelInstructions($0, language: language) }
            #expect(Set(prompts).count == 3)
        }
    }

    @Test func beginnerMayGrowButStaysBeginnerAndIntermediateMayStepBothWays() {
        let beginner = WixGuidanceSession.levelInstructions(.beginner, language: .english)
        #expect(beginner.contains("one small action at a time"))
        #expect(beginner.contains("gradually give somewhat larger instructions"))
        #expect(beginner.contains("Still stay at beginner level"))
        let intermediate = WixGuidanceSession.levelInstructions(.intermediate, language: .english)
        #expect(intermediate.contains("step down a little"))
        #expect(intermediate.contains("or up a little"))
    }

    @Test func advancedOrganizesSectionsAndTasks() {
        let advanced = WixGuidanceSession.levelInstructions(.advanced, language: .english)
        #expect(advanced.contains("technically experienced"))
        #expect(advanced.contains("align each section with its tasks"))
        #expect(WixGuidanceSession.levelInstructions(.advanced, language: .japanese).contains("上級"))
    }

    @Test func theWebsiteHelperPromptCarriesTheLevelTheToolsAndTheProgress() {
        var plan = makePlan()
        plan.sections[0].steps[0].isComplete = true
        plan.currentStepID = "1.2"
        let prompt = AssistantMode.websiteHelper.systemPrompt(language: .english, websiteHelperLevel: .advanced, activePlan: plan)
        #expect(prompt.contains("Advanced level"))
        #expect(prompt.contains("update_guide_progress"))
        #expect(prompt.contains("1 of 3 steps done"))
        #expect(prompt.contains("1.1 Log in to Wix [completed]"))
        #expect(prompt.contains("Current plan step: Pick a template"))
    }

    @Test func theDefaultPromptIsBeginnerWithNoProgressList() {
        let prompt = AssistantMode.websiteHelper.systemPrompt(language: .english)
        #expect(prompt.contains("Beginner level"))
        #expect(!prompt.contains("Guide progress ("))
    }

    @Test func aVeryLongGuideListsOnlyTheFirstSixtySteps() {
        let steps = (1...80).map { WebsitePlanStep(id: "1.\($0)", title: "Step \($0)") }
        let plan = WebsitePlan(id: "p", fileName: "f", importDate: Date(), sections: [WebsitePlanSection(id: "1", title: "S", steps: steps)], currentStepID: nil)
        let summary = WixGuidanceSession.progressSummary(plan, language: .english)
        #expect(summary.contains("1.60 Step 60"))
        #expect(!summary.contains("1.61 Step 61"))
    }
}

struct GuideNavigationPromptTests {
    @Test func startingRevisitingAndFinishingReadNaturallyInBothLanguages() {
        #expect(GuideNavigationPrompt.start(stepTitle: "Log in", isRevisit: false, language: .english).contains("\"Log in\""))
        #expect(GuideNavigationPrompt.start(stepTitle: "Log in", isRevisit: true, language: .english).contains("go back"))
        #expect(GuideNavigationPrompt.start(stepTitle: "ログイン", isRevisit: true, language: .japanese).contains("戻ります"))
        #expect(GuideNavigationPrompt.finished(stepTitle: "ログイン", language: .japanese).contains("次は何をしますか"))
        #expect(GuideNavigationPrompt.finished(stepTitle: "Log in", language: .english).contains("What's next?"))
    }
}
