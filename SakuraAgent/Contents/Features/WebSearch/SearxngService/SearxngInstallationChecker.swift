import Foundation

/// Tells whether the app's private SearXNG instance is fully provisioned at
/// the pinned commit, so `StartupCoordinator` can skip straight to starting
/// it instead of re-running every install step on every launch.
nonisolated struct SearxngInstallationChecker: Sendable {
    private let paths: SearxngPaths
    private let commandRunner: SearxngCommandRunner

    init(paths: SearxngPaths, commandRunner: SearxngCommandRunner) {
        self.paths = paths
        self.commandRunner = commandRunner
    }

    func isInstalled() async -> Bool {
        guard FileManager.default.isExecutableFile(atPath: paths.venvPythonURL.path) else { return false }
        guard
            let recordedVersion = try? String(contentsOf: paths.sourceVersionFile, encoding: .utf8),
            recordedVersion.trimmingCharacters(in: .whitespacesAndNewlines) == SearxngSourceDownloader.pinnedCommit
        else { return false }
        guard let stream = try? commandRunner.run(.checkSearxngImportable) else { return false }
        var sawOK = false
        for await line in stream where line.stream == .standardOutput && line.text.contains("ok") {
            sawOK = true
        }
        return sawOK
    }
}
