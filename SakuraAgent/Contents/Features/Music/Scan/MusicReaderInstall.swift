import Foundation

/// Where the downloaded music reader (Audiveris) lives: under Application Support, never in the app.
nonisolated struct MusicReaderPaths: Sendable {
    let root: URL

    init(root: URL = MusicReaderPaths.defaultRoot) {
        self.root = root
    }

    static var defaultRoot: URL {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("SakuraAgent/MusicReader", isDirectory: true)
    }

    var appBundle: URL { root.appendingPathComponent("Audiveris.app", isDirectory: true) }
    var executable: URL { appBundle.appendingPathComponent("Contents/MacOS/Audiveris") }
    var installRecord: URL { root.appendingPathComponent("installed.json") }
}

/// What is recorded when the reader is installed.
nonisolated struct MusicReaderInstallRecord: Codable, Equatable, Sendable {
    let version: String
    let license: String
    let installedAt: Date
}

/// Whether the reader is installed, read from disk only (no network). Half-finished or removed installs count as not installed.
nonisolated struct MusicReaderInstallState: Sendable {
    private let paths: MusicReaderPaths

    init(paths: MusicReaderPaths = MusicReaderPaths()) {
        self.paths = paths
    }

    func installedRecord() -> MusicReaderInstallRecord? {
        guard FileManager.default.isExecutableFile(atPath: paths.executable.path),
              let data = try? Data(contentsOf: paths.installRecord) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(MusicReaderInstallRecord.self, from: data)
    }

    var isInstalled: Bool { installedRecord() != nil }
}

/// A downloadable build of the reader.
nonisolated struct MusicReaderRelease: Equatable, Sendable {
    let version: String
    let downloadURL: URL
    let sha256: String
    let sizeBytes: Int64
}

/// Which addresses the reader may be downloaded from.
nonisolated enum MusicReaderDownloadPolicy {
    static func isAllowed(_ url: URL) -> Bool {
        url.scheme == "https" && url.host?.lowercased() == "github.com" && url.path.hasPrefix("/Audiveris/audiveris/releases/download/")
    }
}

/// Reads the newest official release from the GitHub releases API (the published asset digest is the checksum).
nonisolated struct MusicReaderReleaseResolver: Sendable {
    static let latestReleaseURL = URL(string: "https://api.github.com/repos/Audiveris/audiveris/releases/latest")!

    private struct Release: Decodable {
        struct Asset: Decodable {
            let name: String
            let size: Int64
            let digest: String?
            let browser_download_url: String
        }
        let tag_name: String
        let assets: [Asset]
    }

    private let fetcher: any RuntimeFeedFetching
    private let architecture: RuntimeArchitecture

    init(fetcher: any RuntimeFeedFetching = URLSessionRuntimeFeedFetcher(), architecture: RuntimeArchitecture = .current) {
        self.fetcher = fetcher
        self.architecture = architecture
    }

    func latestRelease() async throws -> MusicReaderRelease {
        try Self.release(from: try await fetcher.data(from: Self.latestReleaseURL), architecture: architecture)
    }

    static func release(from json: Data, architecture: RuntimeArchitecture) throws -> MusicReaderRelease {
        guard let release = try? JSONDecoder().decode(Release.self, from: json) else { throw RuntimeDownloadError.feedUnreadable }
        let suffix = "-macosx-\(architecture == .arm64 ? "arm64" : "x86_64").dmg"
        guard let asset = release.assets.first(where: { $0.name.hasPrefix("Audiveris-") && $0.name.hasSuffix(suffix) }),
              let url = URL(string: asset.browser_download_url) else { throw RuntimeDownloadError.noMatchingRelease }
        guard MusicReaderDownloadPolicy.isAllowed(url) else { throw RuntimeDownloadError.unsafeDownloadAddress }
        guard let digest = asset.digest, digest.hasPrefix("sha256:"), digest.dropFirst(7).count == 64 else { throw RuntimeDownloadError.checksumMissing }
        return MusicReaderRelease(version: release.tag_name, downloadURL: url, sha256: String(digest.dropFirst(7)).lowercased(), sizeBytes: asset.size)
    }

    /// The component shown in the license warning for a release.
    static func component(for release: MusicReaderRelease) -> MusicReaderComponent {
        MusicReaderComponent(
            name: "Audiveris", version: release.version, license: "AGPL-3.0",
            licenseURL: URL(string: "https://github.com/Audiveris/audiveris/blob/development/LICENSE")!,
            sourceURL: URL(string: "https://github.com/Audiveris/audiveris")!,
            approximateDownloadMegabytes: Int(release.sizeBytes / 1_000_000)
        )
    }
}

/// Takes the app out of a `.dmg` without the person mounting it by hand. A protocol so the installer is tested with a fake.
nonisolated protocol MusicReaderDiskImageTooling: Sendable {
    /// Copies `Audiveris.app` from the image into `destination` (the folder is created; an existing app is not touched).
    func extractApp(fromImage image: URL, to destination: URL) async throws
}

nonisolated enum MusicReaderToolError: Error, Equatable {
    case mountFailed
    case appMissingInImage
    case copyFailed
}

/// The real tool: mounts the image privately and read-only, accepts its license text only because the app has already
/// shown its own license warning, copies the app with `ditto` and unmounts.
nonisolated struct SystemMusicReaderDiskImageTooling: MusicReaderDiskImageTooling {
    func extractApp(fromImage image: URL, to destination: URL) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            DispatchQueue.global().async {
                do {
                    try Self.extractSynchronously(image: image, destination: destination)
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private static func extractSynchronously(image: URL, destination: URL) throws {
        let fileManager = FileManager.default
        let mountPoint = fileManager.temporaryDirectory.appendingPathComponent("reader-mount-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: mountPoint) }

        let attach = Process()
        attach.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        attach.arguments = ["attach", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mountPoint.path, image.path]
        let input = Pipe()
        attach.standardInput = input
        attach.standardOutput = FileHandle.nullDevice
        attach.standardError = FileHandle.nullDevice
        try attach.run()
        // The image's license agreement waits for a "Y".
        input.fileHandleForWriting.write(Data("Y\n".utf8))
        try? input.fileHandleForWriting.close()
        attach.waitUntilExit()
        guard attach.terminationStatus == 0 else { throw MusicReaderToolError.mountFailed }
        defer {
            let detach = Process()
            detach.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
            detach.arguments = ["detach", mountPoint.path, "-force", "-quiet"]
            detach.standardOutput = FileHandle.nullDevice
            detach.standardError = FileHandle.nullDevice
            try? detach.run()
            detach.waitUntilExit()
        }

        let app = mountPoint.appendingPathComponent("Audiveris.app")
        guard fileManager.fileExists(atPath: app.path) else { throw MusicReaderToolError.appMissingInImage }
        try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        let copy = Process()
        copy.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        copy.arguments = [app.path, destination.path]
        copy.standardOutput = FileHandle.nullDevice
        copy.standardError = FileHandle.nullDevice
        try copy.run()
        copy.waitUntilExit()
        guard copy.terminationStatus == 0 else { throw MusicReaderToolError.copyFailed }
    }
}

/// Downloads the reader after the license warning was accepted, checks its SHA-256, takes the app out of the image,
/// runs it once to check it starts, and only then switches to it. A failure leaves an earlier install untouched.
nonisolated struct MusicReaderInstaller: Sendable {
    private let paths: MusicReaderPaths
    private let downloader: any EmbeddedOllamaArchiveDownloading
    private let imageTools: any MusicReaderDiskImageTooling
    private let hashTools: any RuntimeArchiveTooling
    private let processRunner: any ProcessRunner
    private let hasSufficientDiskSpace: @Sendable () -> Bool

    /// The app is about 160 MB installed plus the 85 MB download.
    static let requiredFreeBytes: Int64 = 500_000_000

    init(
        paths: MusicReaderPaths = MusicReaderPaths(),
        downloader: any EmbeddedOllamaArchiveDownloading = URLSessionEmbeddedOllamaArchiveDownloader(),
        imageTools: any MusicReaderDiskImageTooling = SystemMusicReaderDiskImageTooling(),
        hashTools: any RuntimeArchiveTooling = SystemRuntimeArchiveTools(),
        processRunner: any ProcessRunner = FoundationProcessRunner(),
        hasSufficientDiskSpace: @escaping @Sendable () -> Bool = MusicReaderInstaller.defaultHasSufficientDiskSpace
    ) {
        self.paths = paths
        self.downloader = downloader
        self.imageTools = imageTools
        self.hashTools = hashTools
        self.processRunner = processRunner
        self.hasSufficientDiskSpace = hasSufficientDiskSpace
    }

    static func defaultHasSufficientDiskSpace() -> Bool {
        let values = try? MusicReaderPaths.defaultRoot.deletingLastPathComponent()
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        guard let free = values?.volumeAvailableCapacityForImportantUsage else { return true }
        return free >= requiredFreeBytes
    }

    func install(_ release: MusicReaderRelease, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        let fileManager = FileManager.default
        guard MusicReaderDownloadPolicy.isAllowed(release.downloadURL) else { throw RuntimeDownloadError.unsafeDownloadAddress }
        guard hasSufficientDiskSpace() else { throw RuntimeDownloadError.notEnoughDiskSpace }
        try fileManager.createDirectory(at: paths.root, withIntermediateDirectories: true)

        let image = try await downloader.download(from: release.downloadURL) { progress($0 * 0.85) }
        defer { try? fileManager.removeItem(at: image) }
        try Task.checkCancellation()
        guard try hashTools.sha256(of: image).lowercased() == release.sha256.lowercased() else { throw RuntimeDownloadError.checksumMismatch }
        progress(0.88)

        let stagingFolder = paths.root.appendingPathComponent("staging", isDirectory: true)
        let stagedApp = stagingFolder.appendingPathComponent("Audiveris.app", isDirectory: true)
        try? fileManager.removeItem(at: stagingFolder)
        do {
            try await imageTools.extractApp(fromImage: image, to: stagedApp)
            let stagedProgram = stagedApp.appendingPathComponent("Contents/MacOS/Audiveris")
            guard fileManager.isExecutableFile(atPath: stagedProgram.path) else { throw RuntimeDownloadError.programMissingFromArchive }
            progress(0.95)

            // It must start: `-version` prints and exits.
            var output = ""
            for await line in processRunner.run(executableURL: stagedProgram, arguments: ["-version"]) { output += line.text + "\n" }
            guard !output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw RuntimeDownloadError.notUsable(.versionUnreadable)
            }
            try Task.checkCancellation()

            let previous = paths.root.appendingPathComponent("Audiveris.previous", isDirectory: true)
            try? fileManager.removeItem(at: previous)
            if fileManager.fileExists(atPath: paths.appBundle.path) { try fileManager.moveItem(at: paths.appBundle, to: previous) }
            do {
                try fileManager.moveItem(at: stagedApp, to: paths.appBundle)
            } catch {
                if fileManager.fileExists(atPath: previous.path) { try? fileManager.moveItem(at: previous, to: paths.appBundle) }
                throw error
            }
            try? fileManager.removeItem(at: previous)

            let record = MusicReaderInstallRecord(version: release.version, license: "AGPL-3.0", installedAt: Date())
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(record).write(to: paths.installRecord, options: .atomic)
            try? fileManager.removeItem(at: stagingFolder)
            progress(1)
        } catch {
            try? fileManager.removeItem(at: stagingFolder)
            throw error
        }
    }

    /// Removes the reader's files only.
    func remove() throws {
        if FileManager.default.fileExists(atPath: paths.root.path) { try FileManager.default.removeItem(at: paths.root) }
    }
}

/// Offers a newer reader, but only when one is installed. Without an install it makes no request.
nonisolated struct MusicReaderUpdateChecker: Sendable {
    private let state: MusicReaderInstallState
    private let resolver: MusicReaderReleaseResolver

    init(state: MusicReaderInstallState = MusicReaderInstallState(), resolver: MusicReaderReleaseResolver = MusicReaderReleaseResolver()) {
        self.state = state
        self.resolver = resolver
    }

    func availableUpdate() async -> MusicReaderRelease? {
        guard let installed = state.installedRecord(), let latest = try? await resolver.latestRelease(),
              let installedVersion = RuntimeVersion.parse(installed.version), let latestVersion = RuntimeVersion.parse(latest.version),
              latestVersion > installedVersion else { return nil }
        return latest
    }
}
