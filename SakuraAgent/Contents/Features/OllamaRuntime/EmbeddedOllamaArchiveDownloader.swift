import Foundation

/// Downloads a release archive to a temporary file. A protocol so the
/// installer is tested without any network.
nonisolated protocol EmbeddedOllamaArchiveDownloading: Sendable {
    /// Returns the downloaded file's location; the caller deletes it.
    /// `progress` receives 0...1 as bytes arrive.
    func download(from url: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL
}

/// The real download, through `URLSession`, reporting progress.
nonisolated struct URLSessionEmbeddedOllamaArchiveDownloader: EmbeddedOllamaArchiveDownloading {
    func download(from url: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let progressReporter = DownloadProgressReporter(progress: progress)
        let (temporaryFile, response) = try await URLSession.shared.download(from: url, delegate: progressReporter)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        // The system deletes `temporaryFile` when this call returns, so move it somewhere we own.
        let keptFile = FileManager.default.temporaryDirectory.appendingPathComponent("ollama-\(UUID().uuidString).tgz")
        try FileManager.default.moveItem(at: temporaryFile, to: keptFile)
        return keptFile
    }
}

/// Receives byte counts from the running download and turns them into a fraction.
private final class DownloadProgressReporter: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let progress: @Sendable (Double) -> Void

    init(progress: @escaping @Sendable (Double) -> Void) {
        self.progress = progress
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        progress(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
    }

    // Required by the protocol; the async `download(from:delegate:)` hands back the file itself.
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
}
