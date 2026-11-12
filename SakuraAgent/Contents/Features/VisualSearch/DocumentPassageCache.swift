import Foundation
import ManifoldKit

/// Session-only cache of a document's chunked, embedded passages, owned by
/// one chat window's `DocumentSearchScope`. Never written to disk.
///
/// `@MainActor @Observable` (not an `actor`) so `DocumentSearchScope` can
/// read `inProgressFileCount` synchronously for the Folders tab's
/// "Preparing N large files…" line — the heavy work (file I/O, chunking,
/// embedding) still runs off the main actor in a detached task; only the
/// resulting dictionary writes happen here.
@MainActor
@Observable
final class DocumentPassageCache {
    private struct CacheKey: Hashable {
        let path: String
        let modificationDate: Date
        let fileSize: Int
        let language: SupportedLanguage
    }

    private struct CacheEntry {
        var passages: [DocumentPassage]
        var isComplete: Bool
        var approxByteSize: Int
        var lastAccessed: Date
    }

    private var entries: [CacheKey: CacheEntry] = [:]
    private var inFlightTasks: [CacheKey: Task<Void, Never>] = [:]

    private let memoryCapBytes: Int
    private let perFileCapCharacters: Int

    /// Files currently being embedded in full in the background.
    var inProgressFileCount: Int { inFlightTasks.count }

    init(memoryCapBytes: Int = 150 * 1024 * 1024, perFileCapCharacters: Int = 5 * 1024 * 1024) {
        self.memoryCapBytes = memoryCapBytes
        self.perFileCapCharacters = perFileCapCharacters
    }

    func cachedPassages(for fileURL: URL, language: SupportedLanguage) -> (passages: [DocumentPassage], isComplete: Bool)? {
        guard let key = Self.key(for: fileURL, language: language) else { return nil }
        guard var entry = entries[key] else { return nil }
        entry.lastAccessed = Date()
        entries[key] = entry
        return (entry.passages, entry.isComplete)
    }

    /// Stores this pass over `fileURL`. If it was only the inline
    /// (possibly truncated) read — `isComplete == false` — kicks off a
    /// background embed of the whole file, unless one is already running
    /// for this exact file/language.
    func store(passages: [DocumentPassage], isComplete: Bool, for fileURL: URL, language: SupportedLanguage, embeddingBackend: (any EmbeddingBackend)?) {
        guard let key = Self.key(for: fileURL, language: language) else { return }
        insert(passages: passages, isComplete: isComplete, for: key)
        guard !isComplete, inFlightTasks[key] == nil else { return }

        let perFileCapCharacters = perFileCapCharacters
        let task = Task.detached(priority: .utility) {
            guard let fullText = DocumentSnippetExtractor.extractText(from: fileURL, maxCharacters: perFileCapCharacters) else { return }
            let chunks = DocumentPassageChunker.chunk(fullText)
            let embedded = await DocumentPassageEmbedder.embed(chunks: chunks, backend: embeddingBackend)
            await MainActor.run { [weak self] in
                self?.finishBackgroundEmbed(key: key, passages: embedded)
            }
        }
        inFlightTasks[key] = task
    }

    /// Drops every cached entry and cancels every in-flight embed under
    /// `folder` — called when a folder is removed from the scope.
    func invalidate(underFolder folder: URL) {
        let folderPath = folder.path
        for key in entries.keys where key.path.hasPrefix(folderPath) {
            entries.removeValue(forKey: key)
        }
        for key in inFlightTasks.keys where key.path.hasPrefix(folderPath) {
            inFlightTasks[key]?.cancel()
            inFlightTasks.removeValue(forKey: key)
        }
    }

    private func finishBackgroundEmbed(key: CacheKey, passages: [DocumentPassage]) {
        inFlightTasks.removeValue(forKey: key)
        guard !Task.isCancelled else { return }
        insert(passages: passages, isComplete: true, for: key)
    }

    private func insert(passages: [DocumentPassage], isComplete: Bool, for key: CacheKey) {
        let approxBytes = passages.reduce(0) { $0 + $1.text.utf8.count + $1.embedding.count * MemoryLayout<Float>.size }
        entries[key] = CacheEntry(passages: passages, isComplete: isComplete, approxByteSize: approxBytes, lastAccessed: Date())
        evictIfNeeded()
    }

    private func evictIfNeeded() {
        var total = entries.values.reduce(0) { $0 + $1.approxByteSize }
        guard total > memoryCapBytes else { return }
        for (key, entry) in entries.sorted(by: { $0.value.lastAccessed < $1.value.lastAccessed }) {
            guard total > memoryCapBytes else { break }
            entries.removeValue(forKey: key)
            total -= entry.approxByteSize
        }
    }

    private static func key(for fileURL: URL, language: SupportedLanguage) -> CacheKey? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
              let modificationDate = attributes[.modificationDate] as? Date,
              let fileSize = attributes[.size] as? Int
        else { return nil }
        return CacheKey(path: fileURL.path, modificationDate: modificationDate, fileSize: fileSize, language: language)
    }
}
