import Foundation

/// What `RichContentViewerWindowView` can currently display. One case today
/// (`images`, for `search_images` results) — modeled as an enum rather than
/// an image-only type so showing other non-text content later (e.g. a web
/// page preview) is an additive case, not new window/plumbing.
nonisolated enum RichContentPayload: Equatable, Sendable {
    case images(query: String, results: [ImageSearchResult])
}

/// Wraps a `RichContentPayload` with a fresh identity per presentation, so
/// `RichContentViewerController.present(_:)` reliably re-triggers the
/// window-opening `.onChange` even when the same query is searched twice in
/// a row — two payloads with identical content would otherwise compare
/// equal and never fire a second `.onChange`.
nonisolated struct RichContentItem: Identifiable, Equatable, Sendable {
    let id = UUID()
    let payload: RichContentPayload
}
