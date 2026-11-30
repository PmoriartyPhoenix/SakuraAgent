import Testing
import Foundation
@testable import SakuraAgent

struct WebsitePlanFileLoaderTests {
    private let validPlan = """
    # Set up the site
    - [ ] Pick a template
    - [x] Create the account

    ## Pages
    - [ ] Write the home page
    """

    private func makeFile(named name: String, contents: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(name)
        try contents.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    @Test func aHeadedChecklistBecomesAPlanWithItsSteps() throws {
        let plan = try WebsitePlanFileLoader().loadPlan(fromText: validPlan, fileName: "site.md").get()

        #expect(plan.fileName == "site.md")
        #expect(plan.sections.map(\.title) == ["Set up the site", "Pages"])
        #expect(plan.totalStepCount == 3)
        #expect(plan.completedStepCount == 1)
    }

    @Test func textWithNoHeadingIsRejectedWithAClearReason() {
        let result = WebsitePlanFileLoader().loadPlan(fromText: "- [ ] a step\n- [ ] another", fileName: "x.md")
        #expect(result == .failure(.noHeadings))
    }

    @Test func headingsWithoutChecklistItemsAreRejected() {
        let result = WebsitePlanFileLoader().loadPlan(fromText: "# Title\n\nJust some prose, no steps.", fileName: "x.md")
        #expect(result == .failure(.noSteps))
    }

    @Test func blankTextIsRejectedAsEmpty() {
        #expect(WebsitePlanFileLoader().loadPlan(fromText: "  \n ", fileName: "x.md") == .failure(.empty))
    }

    @Test func aMarkdownFileLoadsFromDisk() throws {
        let url = try makeFile(named: "plan.md", contents: validPlan)
        let plan = try WebsitePlanFileLoader().loadPlan(from: url).get()
        #expect(plan.fileName == "plan.md")
        #expect(plan.totalStepCount == 3)
    }

    @Test func aPlainTextFileWithMarkdownInsideLoadsToo() throws {
        let url = try makeFile(named: "plan.txt", contents: validPlan)
        #expect(try WebsitePlanFileLoader().loadPlan(from: url).get().totalStepCount == 3)
    }

    @Test func aMissingFileIsUnreadable() {
        let missing = URL(fileURLWithPath: "/tmp/no-such-plan-\(UUID().uuidString).md")
        #expect(WebsitePlanFileLoader().loadPlan(from: missing) == .failure(.unreadable))
    }

    @Test func aBlankFileOnDiskIsUnreadable() throws {
        let url = try makeFile(named: "blank.md", contents: "   \n")
        #expect(WebsitePlanFileLoader().loadPlan(from: url) == .failure(.unreadable))
    }

    @Test func everyFailureHasADistinctNonEmptyMessage() {
        let errors: [WebsitePlanFileError] = [.unreadable, .empty, .noHeadings, .noSteps]
        let messages = errors.map(\.message)
        #expect(messages.allSatisfy { !$0.isEmpty })
        #expect(Set(messages).count == errors.count)
    }

    @Test func theNoHeadingsAndNoStepsMessagesSayWhatToWrite() {
        #expect(WebsitePlanFileError.noHeadings.message.contains("# heading"))
        #expect(WebsitePlanFileError.noSteps.message.contains("- [ ]"))
    }
}
