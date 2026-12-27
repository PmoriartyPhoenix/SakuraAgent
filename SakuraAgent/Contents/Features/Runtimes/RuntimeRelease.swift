import Foundation

/// The processor type a runtime download is built for.
nonisolated enum RuntimeArchitecture: String, Sendable {
    case arm64
    case x64

    static var current: RuntimeArchitecture {
        #if arch(arm64)
        .arm64
        #else
        .x64
        #endif
    }

    /// The name Node's download files use.
    var nodeName: String { rawValue }

    /// The name Python's standalone build files use.
    var pythonName: String { self == .arm64 ? "aarch64" : "x86_64" }
}

/// One downloadable build of a runtime: which version, where it is, and the checksum its publisher lists.
nonisolated struct RuntimeRelease: Equatable, Sendable {
    let kind: RuntimeKind
    let version: RuntimeVersion
    let downloadURL: URL
    /// Lowercase hex SHA-256 from the publisher's checksum list.
    let sha256: String
}

nonisolated enum RuntimeDownloadError: Error, Equatable {
    case noMatchingRelease
    case checksumMissing
    case unsafeDownloadAddress
    case notEnoughDiskSpace
    case checksumMismatch
    case unsafeArchive
    case programMissingFromArchive
    case notUsable(RuntimeValidationResult)
    case feedUnreadable
}

/// Which addresses a runtime may be downloaded from: https only, on the publishers' own hosts.
nonisolated enum RuntimeDownloadPolicy {
    static func isAllowed(_ url: URL, for kind: RuntimeKind) -> Bool {
        guard url.scheme == "https", let host = url.host?.lowercased() else { return false }
        switch kind {
        case .node:
            return host == "nodejs.org" && url.path.hasPrefix("/dist/")
        case .python:
            return host == "github.com" && url.path.hasPrefix("/astral-sh/python-build-standalone/releases/download/")
        }
    }
}
