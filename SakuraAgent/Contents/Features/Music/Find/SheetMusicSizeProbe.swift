import Foundation

/// Asks a server how big a file is before anything is downloaded, so the confirmation can show it.
nonisolated protocol SheetMusicSizeProbing: Sendable {
    /// The size in bytes, or nil when the server does not say.
    func byteCount(of url: URL) async -> Int64?
}

/// A HEAD request: headers only, no file. A redirect is not followed, so the answer is about this address.
nonisolated struct SheetMusicSizeProbe: SheetMusicSizeProbing {
    private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
        ) { completionHandler(nil) }
    }

    func byteCount(of url: URL) async -> Int64? {
        // Only addresses the download rules would accept are ever contacted.
        guard case .success = SheetMusicDownloadPolicy.kindToDownload(url) else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 15
        let session = URLSession(configuration: .ephemeral, delegate: NoRedirectDelegate(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        guard let (_, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              http.expectedContentLength > 0 else { return nil }
        return http.expectedContentLength
    }
}
