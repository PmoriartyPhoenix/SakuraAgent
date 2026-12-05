import Foundation
import Observation

/// Every document the user attached in this chat window (paperclip or the toolbar's
/// Attach Document button), with its full text. The chat draft only carries a truncated
/// excerpt; `AttachedDocumentToolSource` reads from here so the model can fetch the rest
/// instead of the whole file being pasted into the prompt.
@MainActor
@Observable
final class AttachedDocumentStore {
    /// What `lookup(name:)` found.
    enum LookupResult: Equatable {
        case found(AttachedDocument)
        /// The name matched nothing; carries the attached file names to offer instead.
        case notFound(availableNames: [String])
        /// No name was given (or it matched several) while more than one document is attached.
        case ambiguous(availableNames: [String])
        case nothingAttached
    }

    private(set) var documents: [AttachedDocument] = []

    var isEmpty: Bool { documents.isEmpty }

    /// Adds a document; attaching a file with the same name again replaces the older copy.
    func add(fileName: String, text: String) {
        documents.removeAll { $0.fileName.caseInsensitiveCompare(fileName) == .orderedSame }
        documents.append(AttachedDocument(fileName: fileName, text: text))
    }

    func remove(fileName: String) {
        documents.removeAll { $0.fileName.caseInsensitiveCompare(fileName) == .orderedSame }
    }

    func clear() {
        documents = []
    }

    /// Resolves what the model asked for. A missing or blank name means "the" document when
    /// exactly one is attached. Otherwise the name matches a file name exactly (ignoring case),
    /// then by containing the requested text.
    func lookup(name: String?) -> LookupResult {
        guard !documents.isEmpty else { return .nothingAttached }
        let availableNames = documents.map(\.fileName)
        let requested = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if requested.isEmpty {
            return documents.count == 1 ? .found(documents[0]) : .ambiguous(availableNames: availableNames)
        }
        if let exact = documents.first(where: { $0.fileName.caseInsensitiveCompare(requested) == .orderedSame }) {
            return .found(exact)
        }
        let partialMatches = documents.filter { $0.fileName.localizedCaseInsensitiveContains(requested) }
        switch partialMatches.count {
        case 0: return .notFound(availableNames: availableNames)
        case 1: return .found(partialMatches[0])
        default: return .ambiguous(availableNames: partialMatches.map(\.fileName))
        }
    }
}
