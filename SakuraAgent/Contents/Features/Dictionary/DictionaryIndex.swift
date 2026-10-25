import Foundation

/// In-memory lookup index built from parsed dataset entries.
///
/// Named `DictionaryIndex`, not the `DictionarySQLiteIndex` first sketched
/// in planning: SQLite would need `libsqlite3.tbd` linked into the target
/// (the same manual Xcode step SwiftMath's library needed) for a dataset
/// size — a few hundred thousand entries at most — that's genuinely fine
/// as plain in-memory hash maps. Forward lookup (kanji/reading -> entries)
/// and reverse lookup (English gloss word -> entries) are both O(1)
/// average, with no parsing at lookup time either way.
///
/// `nonisolated` and lock-protected rather than an `actor` or `@MainActor`
/// type: a dataset re-index (`replaceEntries`) can take noticeable time for
/// ~200k JMdict entries and must not block the main actor while it runs,
/// but lookups still need to be callable synchronously from view code.
nonisolated final class DictionaryIndex: @unchecked Sendable {
    private var forward: [String: [DictionaryEntry]] = [:]
    private var reverseByGlossWord: [String: [DictionaryEntry]] = [:]
    private let lock = NSLock()

    /// Swaps in `entries` for `source`, dropping whatever that source
    /// previously contributed first — used both for an initial load and
    /// for replacing stale data after a re-fetch.
    func replaceEntries(_ entries: [DictionaryEntry], for source: DictionarySource) {
        lock.lock()
        defer { lock.unlock() }
        for key in forward.keys {
            forward[key] = forward[key]?.filter { $0.source != source }
        }
        for key in reverseByGlossWord.keys {
            reverseByGlossWord[key] = reverseByGlossWord[key]?.filter { $0.source != source }
        }
        for entry in entries {
            addLocked(entry)
        }
    }

    private func addLocked(_ entry: DictionaryEntry) {
        if !entry.kanji.isEmpty {
            forward[entry.kanji.lowercased(), default: []].append(entry)
        }
        if !entry.reading.isEmpty {
            forward[entry.reading.lowercased(), default: []].append(entry)
        }
        for gloss in entry.glosses {
            for word in Self.tokenize(gloss) {
                reverseByGlossWord[word, default: []].append(entry)
            }
        }
    }

    /// Exact kanji/reading match (case-insensitive, trimmed).
    func lookup(_ text: String) -> [DictionaryEntry] {
        lock.lock()
        defer { lock.unlock() }
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return forward[key] ?? []
    }

    /// Reverse lookup: an English word or short phrase -> every entry whose
    /// gloss contains *all* of its words (word-exact, not full-text search
    /// — enough for "what's the kanji for freedom", not a general English
    /// search engine).
    func lookupByGloss(_ text: String) -> [DictionaryEntry] {
        lock.lock()
        defer { lock.unlock() }
        let words = Self.tokenize(text)
        guard let first = words.first else { return [] }
        var candidates = Set(reverseByGlossWord[first] ?? [])
        for word in words.dropFirst() {
            candidates.formIntersection(reverseByGlossWord[word] ?? [])
        }
        return Array(candidates)
    }

    private static func tokenize(_ text: String) -> [String] {
        text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }
}
