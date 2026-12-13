import Foundation

/// One downloadable Ollama build for macOS: where it comes from and the
/// SHA-256 it must have. The app refuses to run anything that doesn't match.
nonisolated struct EmbeddedOllamaRelease: Equatable, Sendable {
    /// Version without the leading "v", e.g. `0.40.22`.
    let version: String
    let downloadURL: URL
    /// Lowercase hex SHA-256 of the archive.
    let sha256: String

    /// Known-good release used for the first install when GitHub can't be
    /// asked for the newest one (offline, rate-limited). Its checksum is
    /// pinned here, so even this fallback is verified.
    static let pinned = EmbeddedOllamaRelease(
        version: "0.40.22",
        downloadURL: URL(string: "https://github.com/ollama/ollama/releases/download/v0.40.22/ollama-darwin.tgz")!,
        sha256: "52d17a0e4611b998c30aab437361a93503e0a9d0c9dc89e8f7eec21794aaa042"
    )
}

/// Compares dotted version numbers such as `0.40.22` numerically, so
/// `0.9.0 < 0.10.0` (a plain string comparison gets that wrong).
nonisolated enum OllamaVersionComparison {
    /// `true` when `candidate` is strictly newer than `installed`.
    static func isNewer(_ candidate: String, than installed: String) -> Bool {
        let candidateParts = numericParts(candidate)
        let installedParts = numericParts(installed)
        for index in 0..<max(candidateParts.count, installedParts.count) {
            let candidatePart = index < candidateParts.count ? candidateParts[index] : 0
            let installedPart = index < installedParts.count ? installedParts[index] : 0
            if candidatePart != installedPart { return candidatePart > installedPart }
        }
        return false
    }

    /// "v0.40.22" → [0, 40, 22]; a trailing suffix such as "-rc1" is ignored.
    private static func numericParts(_ version: String) -> [Int] {
        let trimmed = version.hasPrefix("v") ? String(version.dropFirst()) : version
        let core = trimmed.prefix { $0.isNumber || $0 == "." }
        return core.split(separator: ".").compactMap { Int($0) }
    }
}
