import Testing
import Foundation
@testable import SakuraAgent

struct MarkdownPlanImporterTests {
    private let importer = MarkdownPlanImporter()

    @Test func parsesHeadingsAndTaskListItemsIntoSectionsAndSteps() throws {
        let markdown = """
        # Section One
        - [ ] Step one
        - [x] Step two

        ## Section Two
        - [ ] Step three
        """
        let plan = try importer.importPlan(markdownText: markdown, fileName: "plan.md")

        #expect(plan.sections.map(\.title) == ["Section One", "Section Two"])
        #expect(plan.sections[0].steps.map(\.title) == ["Step one", "Step two"])
        #expect(plan.sections[0].steps[0].isComplete == false)
        #expect(plan.sections[0].steps[1].isComplete == true)
        #expect(plan.sections[1].steps.map(\.title) == ["Step three"])
    }

    @Test func nonCheckboxListItemsAreNotTreatedAsSteps() throws {
        let markdown = """
        # Notes
        - Just a regular bullet, not a task
        - [ ] But this one is a task
        """
        let plan = try importer.importPlan(markdownText: markdown, fileName: "plan.md")

        #expect(plan.sections[0].steps.map(\.title) == ["But this one is a task"])
    }

    @Test func nestedSublistTasksAreStillFound() throws {
        let markdown = """
        # Section
        - [ ] Top-level step
          - [ ] Nested sub-step
        """
        let plan = try importer.importPlan(markdownText: markdown, fileName: "plan.md")

        #expect(plan.sections[0].steps.map(\.title) == ["Top-level step", "Nested sub-step"])
    }

    @Test func japaneseHeadingsAndStepsParseCorrectly() throws {
        let markdown = """
        # はじめに
        - [ ] サイトを作成する
        - [x] ページを追加する
        """
        let plan = try importer.importPlan(markdownText: markdown, fileName: "計画.md")

        #expect(plan.sections[0].title == "はじめに")
        #expect(plan.sections[0].steps.map(\.title) == ["サイトを作成する", "ページを追加する"])
    }

    @Test func emptyFileThrowsAClearError() {
        #expect(throws: MarkdownPlanImportError.emptyDocument) {
            try importer.importPlan(markdownText: "   \n  ", fileName: "empty.md")
        }
    }

    @Test func fileWithNoHeadingsThrowsAClearError() {
        #expect(throws: MarkdownPlanImportError.noSections) {
            try importer.importPlan(markdownText: "Just a paragraph with no heading at all.", fileName: "noheadings.md")
        }
    }

    @Test func largeFileParsesWithoutError() throws {
        var markdown = ""
        for sectionIndex in 0..<50 {
            markdown += "# Section \(sectionIndex)\n"
            for stepIndex in 0..<20 {
                markdown += "- [ ] Step \(stepIndex)\n"
            }
        }
        let plan = try importer.importPlan(markdownText: markdown, fileName: "huge.md")

        #expect(plan.sections.count == 50)
        #expect(plan.totalStepCount == 1000)
    }

    @Test func currentStepIDDefaultsToTheFirstStep() throws {
        let markdown = """
        # Section
        - [ ] First step
        - [ ] Second step
        """
        let plan = try importer.importPlan(markdownText: markdown, fileName: "plan.md")

        #expect(plan.currentStep?.title == "First step")
    }

    @Test func sameContentAndDateProduceTheSameStablePlanID() {
        let date = Date(timeIntervalSinceReferenceDate: 1000)
        let idOne = MarkdownPlanImporter.makeStablePlanID(markdownText: "# A\n- [ ] x", importDate: date)
        let idTwo = MarkdownPlanImporter.makeStablePlanID(markdownText: "# A\n- [ ] x", importDate: date)
        #expect(idOne == idTwo)
    }

    @Test func differentContentProducesADifferentStablePlanID() {
        let date = Date(timeIntervalSinceReferenceDate: 1000)
        let idOne = MarkdownPlanImporter.makeStablePlanID(markdownText: "# A\n- [ ] x", importDate: date)
        let idTwo = MarkdownPlanImporter.makeStablePlanID(markdownText: "# B\n- [ ] y", importDate: date)
        #expect(idOne != idTwo)
    }
}
