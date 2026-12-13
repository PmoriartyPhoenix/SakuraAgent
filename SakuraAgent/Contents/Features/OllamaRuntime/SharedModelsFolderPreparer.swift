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
/// - If this account can't write to the shared folder (it was created by
///   another account with different permissions), nothing is cloned into it.
///   The server uses this user's own folder instead, which is filled from the
///   models found in the shared folder and the standalone Ollama's folder
///   (cloned when possible, since that only needs this user's own permissions,
///   otherwise copied); anything missing is simply downloaded there. When a
///   model this user downloaded there later turns up in those folders, their
///   downloaded copy is replaced by a clone, which frees its disk space.
nonisolated enum SharedModelsFolderError: Error, Equatable {
    case notWritable
}

nonisolated struct SharedModelsFolderPreparer: Sendable {
    /// macOS's `staff` group, which all local users belong to.
    static let sharedGroupID: UInt32 = 20

    /// What one `prepare()` call did.
    struct Result: Equatable, Sendable {
        /// `true` when the shared folder didn't exist and was created now.
        let createdFolder: Bool
        /// How many model files were cloned (shared folder) or copied (own folder) in.
        let clonedFileCount: Int
        /// The folder the server must use as `OLLAMA_MODELS`.
        let modelsDirectory: URL
        /// `true` when the shared folder wasn't usable and this user's own folder is used.
        let isUsingPrivateFolder: Bool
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
        do {
            if existed {
                try makeDirectoriesShareable(at: modelsDirectory)
            } else {
                try createShareableDirectory(modelsDirectory)
            }
            // Being able to list the folder isn't enough: this account must be able to add to it.
            guard fileManager.isWritableFile(atPath: modelsDirectory.path) else { throw SharedModelsFolderError.notWritable }
        } catch {
            return try preparePrivateFolder()
        }
        let cloned = syncFromStandaloneOllama()
        return Result(createdFolder: !existed, clonedFileCount: cloned, modelsDirectory: modelsDirectory, isUsingPrivateFolder: false)
    }

    /// Fallback when the shared folder can't be written: this user's own folder,
    /// filled with real copies (not clones) of the models the shared folder and
    /// the standalone Ollama already have. Anything else is downloaded there.
    private func preparePrivateFolder() throws -> Result {
        let privateDirectory = paths.privateModelsDirectory
        let existed = FileManager.default.fileExists(atPath: privateDirectory.path)
        try FileManager.default.createDirectory(at: privateDirectory, withIntermediateDirectories: true)
        var copied = 0
        for source in [paths.sharedModelsDirectory, paths.legacyUserModelsDirectory] {
            copied += syncModels(from: source, into: privateDirectory, transfer: Self.cloneOrCopyFile, makeFolder: Self.makePlainFolder, reclaimDownloadedDuplicates: true)
        }
        return Result(createdFolder: !existed, clonedFileCount: copied, modelsDirectory: privateDirectory, isUsingPrivateFolder: true)
    }

    // MARK: - Syncing

    /// Clones what the standalone Ollama has and the shared folder lacks.
    /// Weights ("blobs") go first and the manifests that name them last, so a
    /// manifest never points at a file that isn't there yet. Per-file failures
    /// (for example a different volume, where cloning isn't possible) just skip
    /// that file; the model is downloaded normally instead.
    private func syncFromStandaloneOllama() -> Int {
        syncModels(from: paths.legacyUserModelsDirectory, into: paths.sharedModelsDirectory, transfer: Self.cloneFile, makeFolder: createShareableDirectory)
    }

    /// Brings the models in `models` over to `destinationRoot`: blobs first, then manifests.
    private func syncModels(
        from models: URL,
        into destinationRoot: URL,
        transfer: (URL, URL) -> Bool,
        makeFolder: (URL) throws -> Void,
        reclaimDownloadedDuplicates: Bool = false
    ) -> Int {
        guard FileManager.default.fileExists(atPath: models.path) else { return 0 }
        var transferred = 0
        for subfolder in ["blobs", "manifests"] {
            let source = models.appendingPathComponent(subfolder, isDirectory: true)
            let destination = destinationRoot.appendingPathComponent(subfolder, isDirectory: true)
            transferred += cloneNewFiles(from: source, into: destination, replacingOlder: subfolder == "manifests", transfer: transfer, makeFolder: makeFolder, reclaimDownloadedDuplicates: reclaimDownloadedDuplicates)
        }
        return transferred
    }

    /// Clones every regular file under `source` that is missing under
    /// `destination`. Manifests (`replacingOlder`) are also refreshed when the
    /// standalone copy is newer, because a tag such as `qwen3:8b` can be
    /// updated in place; blobs are named by their content, so they never change.
    private func cloneNewFiles(
        from source: URL,
        into destination: URL,
        replacingOlder: Bool,
        transfer: (URL, URL) -> Bool,
        makeFolder: (URL) throws -> Void,
        reclaimDownloadedDuplicates: Bool
    ) -> Int {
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
                // A blob this user downloaded themselves (for example a model update) that
                // another folder now has too: swap it for a clone so the space is freed.
                if reclaimDownloadedDuplicates, !replacingOlder {
                    replaceDuplicateWithClone(sourceFile, target)
                    continue
                }
                guard replacingOlder,
                      let sourceDate = values.contentModificationDate,
                      let targetDate = (try? target.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
                      sourceDate > targetDate
                else { continue }
                if replaceByTransfer(sourceFile, target, transfer: transfer) { cloned += 1 }
                continue
            }
            do {
                try makeFolder(target.deletingLastPathComponent())
            } catch { continue }
            if transfer(sourceFile, target) { cloned += 1 }
        }
        return cloned
    }

    /// Replaces `target` with a transferred copy of `source`, never leaving it
    /// missing: transfer to a temporary name beside it, then swap into place.
    private func replaceByTransfer(_ source: URL, _ target: URL, transfer: (URL, URL) -> Bool) -> Bool {
        let temporary = target.deletingLastPathComponent().appendingPathComponent(".sync-\(UUID().uuidString)")
        guard transfer(source, temporary) else { return false }
        if rename(temporary.path, target.path) == 0 { return true }
        try? FileManager.default.removeItem(at: temporary)
        return false
    }

    /// Frees the space of a downloaded duplicate. Blobs are named by their content, so
    /// the same name and size means the same file; it is replaced by a clone of the
    /// shared one. Only a clone is allowed: a real copy would save nothing, so if
    /// cloning isn't possible the downloaded file is left exactly as it is.
    private func replaceDuplicateWithClone(_ source: URL, _ target: URL) {
        let sourceSize = (try? source.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
        let targetSize = (try? target.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
        guard let sourceSize, sourceSize == targetSize else { return }
        _ = replaceByTransfer(source, target, transfer: Self.cloneFile)
    }

    /// Instant, space-free copy on APFS; fails (and the file is skipped) on other volumes.
    private static func cloneFile(_ source: URL, _ destination: URL) -> Bool {
        clonefile(source.path, destination.path, 0) == 0
    }

    /// Clone when possible (instant, no extra disk space, and only needs permission to
    /// read the source and write this user's own folder), otherwise a real copy.
    private static func cloneOrCopyFile(_ source: URL, _ destination: URL) -> Bool {
        cloneFile(source, destination) || copyFile(source, destination)
    }

    /// A real, independent copy of the file.
    private static func copyFile(_ source: URL, _ destination: URL) -> Bool {
        (try? FileManager.default.copyItem(at: source, to: destination)) != nil
    }

    private static func makePlainFolder(_ directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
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
