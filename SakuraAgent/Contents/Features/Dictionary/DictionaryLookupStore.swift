import Foundation

/// The one read facade everything else in this feature talks to — Chat
/// Triggers, the standalone lookup window, and kyōiku-kanji enrichment all
/// go through this, never `DictionaryIndex` directly.
nonisolated struct DictionaryLookupStore {
    /// Shared across the app so data `DictionaryUpdateCoordinator` loads at
    /// startup (or on a Settings refresh) is immediately visible everywhere
    /// else — there's only ever one dictionary index, process-wide.
    static let shared = DictionaryIndex()

    private let index: DictionaryIndex

    init(index: DictionaryIndex = DictionaryLookupStore.shared) {
        self.index = index
    }

    /// Exact kanji/reading match.
    func lookup(_ text: String) -> [DictionaryEntry] {
        index.lookup(text)
    }

    /// English word/phrase -> kanji, e.g. "freedom" -> 自由.
    func lookupByGloss(_ text: String) -> [DictionaryEntry] {
        index.lookupByGloss(text)
    }

    /// Whichever direction actually has something — tries the forward
    /// (kanji/reading) lookup first since it's unambiguous, then the
    /// reverse (English gloss) lookup.
    func lookupEitherDirection(_ text: String) -> [DictionaryEntry] {
        let forward = lookup(text)
        return forward.isEmpty ? lookupByGloss(text) : forward
    }
}
