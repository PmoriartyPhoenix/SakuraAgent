import Foundation

/// Finds the newest SearXNG commit upstream.
nonisolated protocol SearxngLatestCommitFetching: Sendable {
    /// The newest commit hash on SearXNG's main branch, or `nil` when it can't be read (offline, rate limited).
    func latestCommit() async -> String?
}

/// Asks GitHub for the newest commit of SearXNG's main branch. The `.sha`
/// media type makes GitHub answer with just the hash, no JSON to parse.
nonisolated struct GitHubSearxngLatestCommitFetcher: SearxngLatestCommitFetching {
    private let urlSession: URLSession

    init(timeout: TimeInterval = 15) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        urlSession = URLSession(configuration: configuration)
    }

    func latestCommit() async -> String? {
        guard let url = URL(string: "https://api.github.com/repos/searxng/searxng/commits/master") else { return nil }
        var request = URLRequest(url: url)
        request.setValue("application/vnd.github.sha", forHTTPHeaderField: "Accept")
        guard
            let (data, response) = try? await urlSession.data(for: request),
            (response as? HTTPURLResponse)?.statusCode == 200,
            let hash = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
            SearxngSourceDownloader.isValidCommit(hash)
        else { return nil }
        return SearxngUpgrader.shortCommit(hash)
    }
}

/// A newer SearXNG than the installed one.
nonisolated struct SearxngAvailableUpgrade: Equatable, Sendable {
    let installedCommit: String
    let latestCommit: String
}

/// Updates the app's private SearXNG to the newest upstream commit, together
/// with the Python packages it requires. SearXNG's packages must move as one
/// set, so they are never upgraded individually: the new source is installed
/// into the existing environment, and pip brings the packages that source
/// asks for with it.
nonisolated struct SearxngUpgrader: Sendable {
    private let paths: SearxngPaths
    private let commandRunner: SearxngCommandRunner
    private let sourceDownloader: SearxngSourceDownloader
    private let latestCommitFetcher: any SearxngLatestCommitFetching

    init(
        paths: SearxngPaths = SearxngPaths(),
        processRunner: any ProcessRunner = FoundationProcessRunner(),
        sourceDownloader: SearxngSourceDownloader = SearxngSourceDownloader(),
        latestCommitFetcher: any SearxngLatestCommitFetching = GitHubSearxngLatestCommitFetcher()
    ) {
        self.paths = paths
        self.commandRunner = SearxngCommandRunner(processRunner: processRunner, paths: paths)
        self.sourceDownloader = sourceDownloader
        self.latestCommitFetcher = latestCommitFetcher
    }

    /// Commit hashes are shown and compared at nine characters.
    static func shortCommit(_ commit: String) -> String { String(commit.prefix(9)) }

    /// The commit the installed source came from, or `nil` when SearXNG isn't installed.
    func installedCommit() -> String? {
        guard
            FileManager.default.isExecutableFile(atPath: paths.venvPythonURL.path),
            let recorded = try? String(contentsOf: paths.sourceVersionFile, encoding: .utf8)
        else { return nil }
        let commit = recorded.trimmingCharacters(in: .whitespacesAndNewlines)
        return SearxngSourceDownloader.isValidCommit(commit) ? commit : nil
    }

    /// The upgrade on offer, or `nil` when SearXNG isn't installed, is already
    /// current, or the newest commit can't be looked up.
    func availableUpgrade() async -> SearxngAvailableUpgrade? {
        guard let installed = installedCommit(), let latest = await latestCommitFetcher.latestCommit() else { return nil }
        // The two hashes may be written at different lengths; one being the start of the other means same commit.
        guard !latest.hasPrefix(installed), !installed.hasPrefix(latest) else { return nil }
        return SearxngAvailableUpgrade(installedCommit: installed, latestCommit: latest)
    }

    /// Replaces the installed source with `commit`'s and reinstalls it, streaming
    /// progress lines. The download comes first, so a network failure leaves the
    /// working install untouched. A failure after that is reported as an error line
    /// and the install check will then offer a clean reinstall.
    func upgrade(to commit: String) -> AsyncStream<ProcessOutputLine> {
        AsyncStream { continuation in
            let task = Task {
                func say(_ text: String, _ stream: ProcessOutputLine.Stream = .standardOutput) {
                    continuation.yield(ProcessOutputLine(stream: stream, text: text))
                }
                do {
                    guard SearxngSourceDownloader.isValidCommit(commit) else { throw SearxngSourceDownloaderError.downloadFailed }
                    say("Downloading search engine \(Self.shortCommit(commit))…")
                    let tarball = try await sourceDownloader.downloadSource(commit: commit)
                    defer { try? FileManager.default.removeItem(at: tarball) }

                    say("Unpacking…")
                    try? FileManager.default.removeItem(at: paths.sourceDirectory)
                    try FileManager.default.createDirectory(at: paths.sourceDirectory, withIntermediateDirectories: true)
                    try await run(.extractSource(tarballURL: tarball), into: continuation)
                    try commit.write(to: paths.sourceVersionFile, atomically: true, encoding: .utf8)

                    say("Updating build tools…")
                    try await run(.installBuildTools, into: continuation)
                    say("Installing the search engine and its packages…")
                    try await run(.installSearxng, into: continuation)
                    say("Search engine updated to \(Self.shortCommit(commit)).")
                } catch {
                    say("Search engine update failed: \(error)", .standardError)
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func run(_ command: SearxngCommand, into continuation: AsyncStream<ProcessOutputLine>.Continuation) async throws {
        for await line in try commandRunner.run(command) {
            try Task.checkCancellation()
            continuation.yield(line)
        }
        try Task.checkCancellation()
    }
}
