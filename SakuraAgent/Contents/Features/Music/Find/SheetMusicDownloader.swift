import Foundation

nonisolated enum SheetMusicDownloadError: Error, Equatable {
    case refused(SheetMusicDownloadRefusal)
    case badStatus(Int)
    case redirectedAwayFromTrustedHost
    case couldNotSave
}

/// A file saved into the app's Music folder. It is only ever read as data, never executed.
nonisolated struct DownloadedSheetMusic: Equatable, Sendable {
    let fileURL: URL
    let kind: SheetMusicFileKind
}

/// Downloads one trusted file after the user confirmed it. This is the only place the app
/// fetches sheet-music files; every rule lives in `SheetMusicDownloadPolicy`.
nonisolated struct SheetMusicDownloader: Sendable {
    /// Where files are saved.
    let destinationFolder: URL

    init(destinationFolder: URL) {
        self.destinationFolder = destinationFolder
    }

    /// Stops any redirect that leaves the trusted rules (a redirect to another host or to http).
    private final class TrustedRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
        ) {
            if let target = request.url, case .success = SheetMusicDownloadPolicy.kindToDownload(target) {
                completionHandler(request)
            } else {
                completionHandler(nil)
            }
        }
    }

    func download(_ url: URL) async throws -> DownloadedSheetMusic {
        let kind: SheetMusicFileKind
        switch SheetMusicDownloadPolicy.kindToDownload(url) {
        case .success(let allowedKind): kind = allowedKind
        case .failure(let refusal): throw SheetMusicDownloadError.refused(refusal)
        }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        let session = URLSession(configuration: configuration, delegate: TrustedRedirectDelegate(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        let (bytes, response) = try await session.bytes(from: url)
        guard let http = response as? HTTPURLResponse else { throw SheetMusicDownloadError.badStatus(0) }
        // A blocked redirect comes back as the 3xx itself.
        if (300..<400).contains(http.statusCode) { throw SheetMusicDownloadError.redirectedAwayFromTrustedHost }
        guard (200..<300).contains(http.statusCode) else { throw SheetMusicDownloadError.badStatus(http.statusCode) }
        let declared = http.expectedContentLength >= 0 ? http.expectedContentLength : nil
        if let refusal = SheetMusicDownloadPolicy.validate(
            kind: kind, contentType: http.value(forHTTPHeaderField: "Content-Type"), byteCount: declared
        ) { throw SheetMusicDownloadError.refused(refusal) }

        // The server may not declare a size, so the cap is enforced while reading too.
        var data = Data()
        for try await byte in bytes {
            data.append(byte)
            if Int64(data.count) > SheetMusicDownloadPolicy.maximumBytes {
                throw SheetMusicDownloadError.refused(.tooLarge(bytes: Int64(data.count)))
            }
        }
        return try save(data, from: url, kind: kind)
    }

    /// Writes the bytes under a safe name, never overwriting an existing file.
    func save(_ data: Data, from url: URL, kind: SheetMusicFileKind) throws -> DownloadedSheetMusic {
        guard !data.isEmpty else { throw SheetMusicDownloadError.refused(.emptyFile) }
        do {
            try FileManager.default.createDirectory(at: destinationFolder, withIntermediateDirectories: true)
            let name = SheetMusicDownloadPolicy.safeFileName(for: url)
            let base = (name as NSString).deletingPathExtension
            let ext = (name as NSString).pathExtension
            var target = destinationFolder.appendingPathComponent(name)
            var counter = 2
            while FileManager.default.fileExists(atPath: target.path) {
                target = destinationFolder.appendingPathComponent(ext.isEmpty ? "\(base)-\(counter)" : "\(base)-\(counter).\(ext)")
                counter += 1
            }
            try data.write(to: target, options: .atomic)
            return DownloadedSheetMusic(fileURL: target, kind: kind)
        } catch let error as SheetMusicDownloadError {
            throw error
        } catch {
            throw SheetMusicDownloadError.couldNotSave
        }
    }
}
