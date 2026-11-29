import Foundation
import PDFKit
import UniformTypeIdentifiers

nonisolated struct DocumentHit: Equatable, Sendable {
    let fileURL: URL
    let title: String
    let snippet: String
    let modified: Date?
    let relevance: Double
}

/// Narrow seam for "find files matching a query in these folders," so
/// `DocumentSearchToolSource` is testable without touching the real
/// Spotlight index.
nonisolated protocol DocumentSearchClient: Sendable {
    func search(query: String, in folders: [URL], maxResults: Int) async throws -> [DocumentHit]
}

/// Reads a file's text and returns a window around the first literal match
/// of a query — the fallback snippet shown before `DocumentPassageRanker`
/// (if it runs at all) replaces it with the best-scoring passage.
nonisolated struct DocumentSnippetExtractor: Sendable {
    let maxSnippetCharacters: Int

    init(maxSnippetCharacters: Int = 400) {
        self.maxSnippetCharacters = maxSnippetCharacters
    }

    func extractSnippet(from fileURL: URL, around query: String) -> String {
        guard let text = Self.extractText(from: fileURL, maxCharacters: 200_000) else { return "" }
        return window(in: text, around: query)
    }

    /// Reads as much of `fileURL`'s text as a text-conforming UTType, PDF
    /// (PDFKit), or rich document (RTF/RTFD/DOC/DOCX, via
    /// `NSAttributedString`'s format auto-detection) can produce, capped at
    /// `maxCharacters`. `nil` for a format none of those three paths can
    /// read.
    static func extractText(from fileURL: URL, maxCharacters: Int) -> String? {
        let type = UTType(filenameExtension: fileURL.pathExtension)
        if type?.conforms(to: .pdf) == true {
            guard let document = PDFDocument(url: fileURL), let text = document.string else { return nil }
            return String(text.prefix(maxCharacters))
        }
        if type == nil || type?.conforms(to: .text) != true {
            // Passing an empty options dictionary lets NSAttributedString
            // infer the format (RTF/RTFD/DOC/DOCX/HTML) from the data
            // itself rather than guessing one from the extension.
            if let attributed = try? NSAttributedString(url: fileURL, options: [:], documentAttributes: nil) {
                return String(attributed.string.prefix(maxCharacters))
            }
        }
        guard let data = try? Data(contentsOf: fileURL, options: .mappedIfSafe),
              let text = String(data: data.prefix(maxCharacters * 4), encoding: .utf8)
        else { return nil }
        return String(text.prefix(maxCharacters))
    }

    private func window(in text: String, around query: String) -> String {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty,
              let range = text.range(of: trimmedQuery, options: [.caseInsensitive, .diacriticInsensitive])
        else {
            return String(text.prefix(maxSnippetCharacters))
        }
        let halfWindow = maxSnippetCharacters / 2
        let lowerBound = text.index(range.lowerBound, offsetBy: -halfWindow, limitedBy: text.startIndex) ?? text.startIndex
        let upperBound = text.index(range.upperBound, offsetBy: halfWindow, limitedBy: text.endIndex) ?? text.endIndex
        return text[lowerBound..<upperBound].trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Finds candidate files with `NSMetadataQuery` scoped to the chosen
/// folders. Spotlight only matches literally — `DocumentPassageRanker` is
/// the semantic second pass on top of whatever this returns.
nonisolated struct SpotlightDocumentSearchClient: DocumentSearchClient {
    private let timeout: TimeInterval
    private let snippetExtractor: DocumentSnippetExtractor

    init(timeout: TimeInterval = 5, snippetExtractor: DocumentSnippetExtractor = DocumentSnippetExtractor()) {
        self.timeout = timeout
        self.snippetExtractor = snippetExtractor
    }

    func search(query: String, in folders: [URL], maxResults: Int = 15) async throws -> [DocumentHit] {
        guard !folders.isEmpty, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        let items = await Self.runQuery(query: query, folders: folders, timeout: timeout)
        return items.prefix(maxResults).compactMap { item -> DocumentHit? in
            guard let path = item.value(forAttribute: NSMetadataItemPathKey) as? String else { return nil }
            let fileURL = URL(fileURLWithPath: path)
            let title = (item.value(forAttribute: NSMetadataItemDisplayNameKey) as? String) ?? fileURL.lastPathComponent
            let modified = item.value(forAttribute: NSMetadataItemFSContentChangeDateKey) as? Date
            let rawRelevance = (item.value(forAttribute: NSMetadataQueryResultContentRelevanceAttribute) as? Double) ?? 0.5
            let relevance = rawRelevance.isFinite ? min(max(rawRelevance, 0), 1) : 0.5
            let snippet = snippetExtractor.extractSnippet(from: fileURL, around: query)
            return DocumentHit(fileURL: fileURL, title: title, snippet: snippet, modified: modified, relevance: relevance)
        }
    }

    @MainActor
    private static func runQuery(query: String, folders: [URL], timeout: TimeInterval) async -> [NSMetadataItem] {
        await withCheckedContinuation { continuation in
            let metadataQuery = NSMetadataQuery()
            metadataQuery.searchScopes = folders
            metadataQuery.predicate = NSPredicate(
                format: "kMDItemTextContent CONTAINS[cd] %@ OR kMDItemDisplayName CONTAINS[cd] %@",
                query, query
            )
            metadataQuery.sortDescriptors = [NSSortDescriptor(key: NSMetadataQueryResultContentRelevanceAttribute, ascending: false)]

            let resumeState = SpotlightQueryResumeState()

            // Reads the results itself so callers (including @Sendable
            // closures) never need to capture the non-Sendable query.
            func finish() {
                guard resumeState.tryResume() else { return }
                let items = (metadataQuery.results as? [NSMetadataItem]) ?? []
                metadataQuery.disableUpdates()
                metadataQuery.stop()
                continuation.resume(returning: items)
            }

            let observerToken = NotificationCenter.default.addObserver(
                forName: .NSMetadataQueryDidFinishGathering,
                object: metadataQuery,
                queue: .main
            ) { _ in
                // Delivered on the main queue, so it is safe to call `finish`
                // (which reads the main-actor-confined query) here.
                MainActor.assumeIsolated {
                    finish()
                }
            }
            resumeState.observerToken = observerToken

            metadataQuery.start()

            DispatchQueue.main.asyncAfter(deadline: .now() + timeout) {
                finish()
            }
        }
    }
}

/// Guards against the finish-gathering notification and the timeout both
/// firing — whichever runs first removes the observer and wins; the other
/// is a no-op.
private nonisolated final class SpotlightQueryResumeState: @unchecked Sendable {
    private let lock = NSLock()
    private var didResume = false
    var observerToken: NSObjectProtocol?

    func tryResume() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !didResume else { return false }
        didResume = true
        if let observerToken {
            NotificationCenter.default.removeObserver(observerToken)
        }
        return true
    }
}
