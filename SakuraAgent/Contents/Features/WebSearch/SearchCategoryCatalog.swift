import Foundation

/// SearXNG's standard search categories — a fixed taxonomy, stable across
/// instances, unlike the engine list (which varies per instance and is
/// fetched live via `SearxngConfigClient`). Used both for the hint/block
/// checklists in Settings and for the `search_web` tool's `category`
/// parameter the model can set.
nonisolated enum SearchCategoryCatalog {
    struct Category: Identifiable, Equatable, Sendable {
        let id: String
        let displayName: String
    }

    static let categories: [Category] = [
        Category(id: "general", displayName: "General"),
        Category(id: "news", displayName: "News"),
        Category(id: "science", displayName: "Science"),
        Category(id: "it", displayName: "IT"),
        Category(id: "images", displayName: "Images"),
        Category(id: "videos", displayName: "Videos"),
        Category(id: "music", displayName: "Music"),
        Category(id: "map", displayName: "Map"),
        Category(id: "social media", displayName: "Social Media"),
        Category(id: "files", displayName: "Files"),
    ]

    /// Japan Search is a national digital archive aggregating Japan's
    /// historical and cultural assets — no single SearXNG category covers
    /// that, but its own content (confirmed via its live API: paintings,
    /// photos, archival documents, recordings, films, historical maps,
    /// museum/library records) overlaps real SearXNG categories closely
    /// enough to piggyback on them, rather than inventing a new one.
    /// `CategorizedWebSearchToolSource` queries Japan Search whenever the
    /// resolved category set hits any of these, alongside SearXNG — it's
    /// never used as a `categories=` value sent to SearXNG itself.
    static let japanSearchTriggerCategories: Set<String> = ["images", "videos", "music", "files", "map"]

    static func displayName(for id: String) -> String {
        categories.first { $0.id == id }?.displayName ?? id.capitalized
    }
}
