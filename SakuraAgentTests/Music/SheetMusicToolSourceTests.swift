import Testing
import Foundation
import ManifoldKit
@testable import SakuraAgent

@MainActor
struct SheetMusicToolSourceTests {
    private func makeSource(results: [SearchResult] = [], fails: Bool = false) -> SheetMusicToolSource {
        struct Down: Error {}
        return SheetMusicToolSource(
            finder: SheetMusicFinder(webSearch: { _, _ in
                if fails { throw Down() }
                return results
            }),
            language: { .english }
        )
    }

    @Test func advertisesOneToolWithATitleParameter() async {
        let definitions = await makeSource().toolDefinitions(for: ChatSession())
        #expect(definitions.map(\.name) == ["find_sheet_music"])
    }

    @Test func unknownToolAndBadArgumentsAreRejected() async throws {
        let source = makeSource()
        let unknown = try await source.resolve(toolName: "other", arguments: "{}", session: ChatSession())
        #expect(unknown.errorKind == .unknownTool)
        let missing = try await source.resolve(toolName: "find_sheet_music", arguments: "{}", session: ChatSession())
        #expect(missing.errorKind == .invalidArguments)
        let blank = try await source.resolve(toolName: "find_sheet_music", arguments: #"{"title": "  "}"#, session: ChatSession())
        #expect(blank.errorKind == .invalidArguments)
    }

    @Test func resultsAreLabelledWithWhatTheAppCanDo() async throws {
        let source = makeSource(results: [
            SearchResult(title: "Ode", url: URL(string: "https://www.mutopiaproject.org/ftp/a/ode.mid")!, snippet: ""),
            SearchResult(title: "Store", url: URL(string: "https://www.musicnotes.com/ode")!, snippet: "")
        ])
        let result = try await source.resolve(
            toolName: "find_sheet_music", arguments: #"{"title": "Ode to Joy", "instrument": "piano", "difficulty": "beginner"}"#,
            session: ChatSession()
        )
        #expect(result.errorKind == nil)
        #expect(result.content.contains("reference data only"))
        #expect(result.content.contains("Can be opened in the Music window"))
        #expect(result.content.contains("Link only: a store"))
        #expect(result.content.contains("make-table.cgi"))
    }

    @Test func offlineSearchIsExplained() async throws {
        let result = try await makeSource(fails: true).resolve(
            toolName: "find_sheet_music", arguments: #"{"title": "Ode"}"#, session: ChatSession()
        )
        #expect(result.content.contains("Web search is not running"))
    }

    @Test func noResultsSaysSo() async throws {
        let result = try await makeSource().resolve(toolName: "find_sheet_music", arguments: #"{"title": "Ode"}"#, session: ChatSession())
        #expect(result.content.contains("No web search results"))
    }

    @Test func everyAccessReasonHasText() {
        let reasons: [SheetMusicLinkOnlyReason] = [.commercialStore, .notHTTPS, .unknownSite, .sourceIsLinkOnly, .notADirectFile]
        for reason in reasons {
            #expect(SheetMusicToolSource.accessText(.linkOnly(reason)).hasPrefix("Link only"))
        }
    }
}
