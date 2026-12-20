import Foundation

nonisolated enum SheetMusicDownloadRefusal: Error, Equatable, Sendable {
    case notAllowedToDownload
    case tooLarge(bytes: Int64)
    case unexpectedContentType(String?)
    case emptyFile
}

/// The rules a download must pass, checked before and after the network call.
nonisolated enum SheetMusicDownloadPolicy {
    /// About 25 MB, the most the app will save for one score.
    static let maximumBytes: Int64 = 25 * 1024 * 1024

    /// The kind to download for a URL, or why it is refused (https, trusted host, direct file).
    static func kindToDownload(_ url: URL) -> Result<SheetMusicFileKind, SheetMusicDownloadRefusal> {
        if case .download(let kind, _) = SheetMusicResultClassifier.classify(url) { return .success(kind) }
        return .failure(.notAllowedToDownload)
    }

    /// Checks the response headers (content type and size) before saving anything.
    static func validate(kind: SheetMusicFileKind, contentType: String?, byteCount: Int64?) -> SheetMusicDownloadRefusal? {
        if let byteCount, byteCount > maximumBytes { return .tooLarge(bytes: byteCount) }
        if let byteCount, byteCount == 0 { return .emptyFile }
        // "application/pdf; charset=binary" counts as "application/pdf".
        let bare = contentType?.split(separator: ";").first.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        guard let bare, kind.acceptedContentTypes.contains(bare) else { return .unexpectedContentType(contentType) }
        return nil
    }

    /// A safe file name for saving: the URL's last component with only plain characters, never a path.
    static func safeFileName(for url: URL) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        let cleaned = url.lastPathComponent.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        let name = String(cleaned).trimmingCharacters(in: CharacterSet(charactersIn: "."))
        // A name with no letters or digits (for example just "_") is not a usable file name.
        return name.unicodeScalars.contains(where: { CharacterSet.alphanumerics.contains($0) }) ? name : "score"
    }
}
