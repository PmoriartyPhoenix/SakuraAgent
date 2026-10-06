import Foundation

/// One web search result (plan: "keep title, URL, and a trimmed snippet").
nonisolated struct SearchResult: Equatable, Sendable {
    let title: String
    let url: URL
    let snippet: String
}
