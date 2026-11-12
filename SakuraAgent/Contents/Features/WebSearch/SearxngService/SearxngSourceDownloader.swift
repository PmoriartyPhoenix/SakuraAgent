import Foundation

nonisolated enum SearxngSourceDownloaderError: Error, Equatable {
    case downloadFailed
}

/// Downloads a pinned commit of SearXNG's source as a tarball, straight from
/// GitHub's commit-archive endpoint — no `git` required, unlike the official
/// non-Docker install instructions, since this app doesn't otherwise need
/// git. A pinned commit (rather than `HEAD`/`master`) makes installs
/// reproducible and lets `SearxngInstallationChecker` detect a stale
/// extraction by comparing against `pinnedCommit`.
nonisolated struct SearxngSourceDownloader: Sendable {
    /// The exact commit this app knows how to provision — bump deliberately,
    /// not automatically, since every bump should be checked against the
    /// steps in `SearxngCommand` still being correct for that version.
    static let pinnedCommit = "ac11e14c5"

    private let urlSession: URLSession

    init(timeout: TimeInterval = 120) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        self.urlSession = URLSession(configuration: configuration)
    }

    /// Downloads the pinned commit's tarball to a temporary file and returns
    /// its URL. The caller (`SearxngCommandRunner.extractSource`) is
    /// responsible for extracting and then deleting it.
    func downloadPinnedSource() async throws -> URL {
        guard let url = URL(string: "https://github.com/searxng/searxng/archive/\(Self.pinnedCommit).tar.gz") else {
            throw SearxngSourceDownloaderError.downloadFailed
        }
        let (fileURL, response) = try await urlSession.download(from: url)
        guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
            throw SearxngSourceDownloaderError.downloadFailed
        }
        let destination = FileManager.default.temporaryDirectory.appendingPathComponent("searxng-\(Self.pinnedCommit).tar.gz")
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: fileURL, to: destination)
        return destination
    }
}
