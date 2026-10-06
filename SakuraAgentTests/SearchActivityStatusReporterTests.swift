import Testing
import Foundation
@testable import SakuraAgent

struct SearchActivityStatusReporterTests {
    @Test @MainActor func startsIdle() {
        #expect(SearchActivityStatusReporter().phase == .idle)
    }

    @Test @MainActor func reportSearchingSetsTheQuery() {
        let reporter = SearchActivityStatusReporter()
        reporter.reportSearching(query: "Wix pages")
        #expect(reporter.phase == .searching(query: "Wix pages"))
    }

    @Test @MainActor func reportReadingResultsSetsTheSiteNames() {
        let reporter = SearchActivityStatusReporter()
        reporter.reportReadingResults(siteNames: ["wix.com", "support.wix.com"])
        #expect(reporter.phase == .readingResults(siteNames: ["wix.com", "support.wix.com"]))
    }

    @Test @MainActor func reportWritingAnswerSetsThatPhase() {
        let reporter = SearchActivityStatusReporter()
        reporter.reportWritingAnswer()
        #expect(reporter.phase == .writingAnswer)
    }

    @Test @MainActor func reportCollapsedSetsTheSources() {
        let reporter = SearchActivityStatusReporter()
        let source = SearchResult(title: "A", url: URL(string: "https://example.com")!, snippet: "s")
        reporter.reportCollapsed(sources: [source])
        #expect(reporter.phase == .collapsed(sources: [source]))
    }

    @Test @MainActor func resetReturnsToIdle() {
        let reporter = SearchActivityStatusReporter()
        reporter.reportWritingAnswer()
        reporter.reset()
        #expect(reporter.phase == .idle)
    }
}
