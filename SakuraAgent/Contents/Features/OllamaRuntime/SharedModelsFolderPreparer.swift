import Foundation

/// Gets the shared models folder ready so every user account on the Mac can
/// both read the models already downloaded and add new ones, and keeps it up
/// to date with a standalone Ollama's own models.
///
/// - The folder is created with group `staff` (every standard macOS user is a
///   member) and group-write permission; the server is launched with a
///   group-writable `umask`, so files and folders it creates stay shareable.
/// - On every launch, models in `~/.ollama/models` that the shared folder
///   doesn't have yet (or has an older manifest of) are cloned in. APFS cloning
///   is instant and uses no extra disk space, so a model downloaded by any
///   other Ollama on this Mac is picked up without being stored twice. Files are
///   never copied the other way and nothing is ever deleted.
nonisolated struct SharedModelsFolderPreparer: Sendable {
    /// macOS's `staff` group, which all local users belong to.
    static let sharedGroupID: UInt32 = 20

    /// What one `prepare()` call did.
    struct Result: Equatable, Sendable {
        /// `true` when the shared folder didn't exist and was created now.
        let createdFolder: Bool
        /// How many model files were cloned in from the standalone Ollama's folder.
        let clonedFileCount: Int
    }

    private let paths: EmbeddedOllamaPaths

    init(paths: EmbeddedOllamaPaths) {
        self.paths = paths
    }

    @discardableResult
    func prepare() throws -> Result {
        let fileManager = FileManager.default
        let modelsDirectory = paths.sharedModelsDirectory
        let existed = fileManager.fileExists(atPath: modelsDirectory.path)
        if existed {
            try makeDirectoriesShareable(at: modelsDirectory)
        } else {
            try createShareableDirectory(modelsDirectory)
        }
        let cloned = syncFromStandaloneOllama()
        return Result(createdFolder: !existed, clonedFileCount: cloned)
    }

    // MARK: - Syncing

    /// Clones what the standalone Ollama has and the shared folder lacks.
    /// Weights ("blobs") go first and the manifests that name them last, so a
    /// manifest never points at a file that isn't there yet. Per-file failures
    /// (for example a different volume, where cloning isn't possible) just skip
    /// that file; the model is downloaded normally instead.
    private func syncFromStandaloneOllama() -> Int {
        let legacy = paths.legacyUserModelsDirectory
        guard FileManager.default.fileExists(atPath: legacy.path) else { return 0 }
        var cloned = 0
        for subfolder in ["blobs", "manifests"] {
            let source = legacy.appendingPathComponent(subfolder, isDirectory: true)
            let destination = paths.sharedModelsDirectory.appendingPathComponent(subfolder, isDirectory: true)
            cloned += cloneNewFiles(from: source, into: destination, replacingOlder: subfolder == "manifests")
        }
        return cloned
    }

    /// Clones every regular file under `source` that is missing under
    /// `destination`. Manifests (`replacingOlder`) are also refreshed when the
    /// standalone copy is newer, because a tag such as `qwen3:8b` can be
    /// updated in place; blobs are named by their content, so they never change.
    private func cloneNewFiles(from source: URL, into destination: URL, replacingOlder: Bool) -> Int {
        let fileManager = FileManager.default
        guard let enumerator = fileManager.enumerator(at: source, includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey]) else { return 0 }
        var cloned = 0
        // The enumerator reports resolved paths (for example `/private/var/…`
        // for `/var/…`), so measure each file against the resolved source folder.
        let resolvedSourcePath = source.resolvingSymlinksInPath().path
        for case let sourceFile as URL in enumerator {
            guard let values = try? sourceFile.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey]), values.isRegularFile == true else { continue }
            let relativePath = String(sourceFile.resolvingSymlinksInPath().path.dropFirst(resolvedSourcePath.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let target = destination.appendingPathComponent(relativePath)

            if fileManager.fileExists(atPath: target.path) {
                guard replacingOlder,
                      let sourceDate = values.contentModificationDate,
                      let targetDate = (try? target.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
                      sourceDate > targetDate
                else { continue }
                if replaceByCloning(sourceFile, target) { cloned += 1 }
                continue
            }
            do {
                try createShareableDirectory(target.deletingLastPathComponent())
            } catch { continue }
            if clonefile(sourceFile.path, target.path, 0) == 0 { cloned += 1 }
        }
        return cloned
    }

    /// Replaces `target` with a clone of `source`, never leaving it missing:
    /// clone to a temporary name beside it, then swap into place.
    private func replaceByCloning(_ source: URL, _ target: URL) -> Bool {
        let temporary = target.deletingLastPathComponent().appendingPathComponent(".sync-\(UUID().uuidString)")
        guard clonefile(source.path, temporary.path, 0) == 0 else { return false }
        if rename(temporary.path, target.path) == 0 { return true }
        try? FileManager.default.removeItem(at: temporary)
        return false
    }

    // MARK: - Permissions

    /// Creates `directory` and any missing parents, each group `staff`, mode 775.
    private func createShareableDirectory(_ directory: URL) throws {
        let fileManager = FileManager.default
        guard !fileManager.fileExists(atPath: directory.path) else { return }
        let parent = directory.deletingLastPathComponent()
        if parent.path != directory.path { try createShareableDirectory(parent) }
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: false)
        try shareWithGroup(directory)
    }

    /// Group `staff` + read/write/search for owner and group. `chmod` is used
    /// after creation because `createDirectory` is subject to the umask.
    private func shareWithGroup(_ directory: URL) throws {
        try? FileManager.default.setAttributes([.groupOwnerAccountID: NSNumber(value: Self.sharedGroupID)], ofItemAtPath: directory.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o775], ofItemAtPath: directory.path)
    }

    /// Every directory below `root` is opened up to the group. Files are left
    /// alone: model files never change once downloaded.
    private func makeDirectoriesShareable(at root: URL) throws {
        let fileManager = FileManager.default
        try shareWithGroup(root)
        guard let enumerator = fileManager.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey]) else { return }
        for case let url as URL in enumerator {
            guard (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { continue }
            // Folders owned by another account can't be changed; they were already shared by that account.
            try? shareWithGroup(url)
        }
    }
}
