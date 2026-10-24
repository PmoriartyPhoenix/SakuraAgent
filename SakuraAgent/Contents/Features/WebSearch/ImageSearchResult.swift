import Foundation

/// One image search result — the richer sibling of `SearchResult` for
/// `search_images`, whose matches are rendered in
/// `RichContentViewerWindowView` rather than folded into the chat
/// transcript as sanitized text.
nonisolated struct ImageSearchResult: Equatable, Sendable {
    let title: String
    let pageURL: URL
    let imageURL: URL
}
