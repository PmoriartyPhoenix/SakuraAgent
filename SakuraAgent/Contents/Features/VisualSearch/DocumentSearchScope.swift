import Foundation
import Observation

/// The folders `search_documents` is allowed to look in, scoped to one chat
/// window and never persisted (plan: "the selection only for the session
/// window") — owned by `ChatRuntimeCoordinator`, not a settings store.
@MainActor
@Observable
final class DocumentSearchScope {
    private(set) var folders: [URL] = []
    let cache = DocumentPassageCache()

    /// Files currently being embedded in full in the background — drives
    /// the Folders tab's "Preparing N large files…" line.
    var preparingLargeFileCount: Int { cache.inProgressFileCount }

    func addFolders(_ urls: [URL]) {
        for url in urls where !folders.contains(url) {
            folders.append(url)
        }
    }

    func removeFolder(_ url: URL) {
        folders.removeAll { $0 == url }
        cache.invalidate(underFolder: url)
    }
}
