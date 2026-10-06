import Foundation
import Observation

/// Steps of the plan's "live search status text": "Searching the web
/// for: <exact query>", then "Reading results from <site names>", then
/// "Writing the answer" once generation starts; after the reply it
/// collapses to a quiet "Searched the web for ..." line with the sources.
nonisolated enum SearchActivityStatusPhase: Equatable, Sendable {
    case idle
    case searching(query: String)
    case readingResults(siteNames: [String])
    case writingAnswer
    case collapsed(sources: [SearchResult])
}

/// A side channel `SearxngWebSearchRuntime` reports into while
/// `search(query:)` is still running, independent of ManifoldKit's chat
/// transcript (which has no hook for streaming status during a search
/// call — see `Docs/Decisions/Package-Choices.md`). `SearchActivityStatusView`
/// observes this directly.
@MainActor
@Observable
final class SearchActivityStatusReporter {
    private(set) var phase: SearchActivityStatusPhase = .idle

    func reportSearching(query: String) {
        phase = .searching(query: query)
    }

    func reportReadingResults(siteNames: [String]) {
        phase = .readingResults(siteNames: siteNames)
    }

    func reportWritingAnswer() {
        phase = .writingAnswer
    }

    func reportCollapsed(sources: [SearchResult]) {
        phase = .collapsed(sources: sources)
    }

    func reset() {
        phase = .idle
    }
}
