import Foundation

/// Guards against starting a multi-gigabyte `ollama pull` when there isn't
/// room for it. Ollama doesn't expose a model's download size up front, so
/// this is a conservative floor rather than a per-model exact check.
nonisolated enum DiskSpaceChecker {
    static let minimumFreeBytesForModelPull: Int64 = 10_000_000_000 // 10 GB

    /// True if there's at least `minimumFreeBytesForModelPull` free at `url`.
    /// Fails open (returns `true`) if free space can't be determined, so an
    /// unrelated filesystem-API error never blocks a pull that would
    /// otherwise succeed.
    static func hasSufficientSpaceForModelPull(at url: URL = FileManager.default.homeDirectoryForCurrentUser) -> Bool {
        guard
            let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
            let available = values.volumeAvailableCapacityForImportantUsage
        else {
            return true
        }
        return available >= minimumFreeBytesForModelPull
    }
}
