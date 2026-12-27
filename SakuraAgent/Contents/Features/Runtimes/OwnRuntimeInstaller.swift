import Foundation

/// Downloads an official Node or Python build into the app's own folder, proves it is the file the publisher
/// released (SHA-256), unpacks it safely, runs it once to check its version, and only then makes it the active copy.
/// Anything that fails leaves a previously installed copy untouched.
nonisolated struct OwnRuntimeInstaller: Sendable {
    private let paths: RuntimeOwnCopyPaths
    private let downloader: any EmbeddedOllamaArchiveDownloading
    private let tools: any RuntimeArchiveTooling
    private let validator: RuntimeLocationValidator
    private let hasSufficientDiskSpace: @Sendable () -> Bool

    /// About 400 MB covers the largest download plus its unpacked copy.
    static let requiredFreeBytes: Int64 = 400_000_000

    init(
        paths: RuntimeOwnCopyPaths = RuntimeOwnCopyPaths(),
        downloader: any EmbeddedOllamaArchiveDownloading = URLSessionEmbeddedOllamaArchiveDownloader(),
        tools: any RuntimeArchiveTooling = SystemRuntimeArchiveTools(),
        validator: RuntimeLocationValidator = RuntimeLocationValidator(),
        hasSufficientDiskSpace: @escaping @Sendable () -> Bool = OwnRuntimeInstaller.defaultHasSufficientDiskSpace
    ) {
        self.paths = paths
        self.downloader = downloader
        self.tools = tools
        self.validator = validator
        self.hasSufficientDiskSpace = hasSufficientDiskSpace
    }

    static func defaultHasSufficientDiskSpace() -> Bool {
        let values = try? RuntimeOwnCopyPaths.defaultRoot.deletingLastPathComponent()
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        guard let free = values?.volumeAvailableCapacityForImportantUsage else { return true }
        return free >= requiredFreeBytes
    }

    /// The version recorded for an installed copy, or `nil` when none is installed.
    func installedVersion(of kind: RuntimeKind) -> RuntimeVersion? {
        guard let text = try? String(contentsOf: versionFile(kind), encoding: .utf8) else { return nil }
        return RuntimeVersion.parse(text)
    }

    /// Installs `release` and returns the version that was checked. `progress` receives 0...1.
    @discardableResult
    func install(_ release: RuntimeRelease, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> RuntimeVersion {
        let fileManager = FileManager.default
        guard RuntimeDownloadPolicy.isAllowed(release.downloadURL, for: release.kind) else { throw RuntimeDownloadError.unsafeDownloadAddress }
        guard hasSufficientDiskSpace() else { throw RuntimeDownloadError.notEnoughDiskSpace }
        try fileManager.createDirectory(at: paths.root, withIntermediateDirectories: true)

        // The download fills the first 90% of the bar; checking and unpacking fill the rest.
        let archive = try await downloader.download(from: release.downloadURL) { progress($0 * 0.9) }
        defer { try? fileManager.removeItem(at: archive) }
        try Task.checkCancellation()

        guard try tools.sha256(of: archive).lowercased() == release.sha256.lowercased() else { throw RuntimeDownloadError.checksumMismatch }
        progress(0.92)

        // Check every entry before unpacking anything.
        guard RuntimeArchiveSafety.isSafe(entryPaths: try await tools.entryPaths(of: archive)) else { throw RuntimeDownloadError.unsafeArchive }

        // Unpack beside the working copy; nothing is switched until it all checks out.
        let staging = paths.root.appendingPathComponent("\(release.kind.rawValue).partial", isDirectory: true)
        let finalDirectory = paths.directory(for: release.kind)
        let previous = paths.root.appendingPathComponent("\(release.kind.rawValue).previous", isDirectory: true)
        try? fileManager.removeItem(at: staging)
        do {
            try await tools.extract(archive: archive, into: staging)
            let program = staging.appendingPathComponent("bin/\(release.kind.executableName)")
            guard fileManager.fileExists(atPath: program.path) else { throw RuntimeDownloadError.programMissingFromArchive }
            try fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
            progress(0.96)

            let result = await validator.validate(program, as: release.kind)
            guard case .valid(let version) = result else { throw RuntimeDownloadError.notUsable(result) }
            try Task.checkCancellation()
            try "\(version)".write(to: staging.appendingPathComponent("installed-version.txt"), atomically: true, encoding: .utf8)

            // Swap in the new copy, keeping the old one until the move has worked.
            try? fileManager.removeItem(at: previous)
            if fileManager.fileExists(atPath: finalDirectory.path) { try fileManager.moveItem(at: finalDirectory, to: previous) }
            do {
                try fileManager.moveItem(at: staging, to: finalDirectory)
            } catch {
                if fileManager.fileExists(atPath: previous.path) { try? fileManager.moveItem(at: previous, to: finalDirectory) }
                throw error
            }
            try? fileManager.removeItem(at: previous)
            progress(1)
            return version
        } catch {
            try? fileManager.removeItem(at: staging)
            throw error
        }
    }

    /// Deletes the app's own copy of a runtime. Other copies are never touched.
    func remove(_ kind: RuntimeKind) throws {
        let directory = paths.directory(for: kind)
        if FileManager.default.fileExists(atPath: directory.path) { try FileManager.default.removeItem(at: directory) }
    }

    private func versionFile(_ kind: RuntimeKind) -> URL {
        paths.directory(for: kind).appendingPathComponent("installed-version.txt")
    }
}
