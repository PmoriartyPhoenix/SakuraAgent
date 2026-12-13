import Foundation

/// Tells whether the app's private SearXNG instance is fully provisioned (at the
/// pinned commit or a newer one the upgrade installed), so `StartupCoordinator` can skip straight to starting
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
        // Any recorded commit counts: the upgrade moves the install past the pinned one.
        guard
            let recordedVersion = try? String(contentsOf: paths.sourceVersionFile, encoding: .utf8),
            SearxngSourceDownloader.isValidCommit(recordedVersion.trimmingCharacters(in: .whitespacesAndNewlines))
        else { return false }
        guard let stream = try? commandRunner.run(.checkSearxngImportable) else { return false }
        var sawOK = false
        for await line in stream where line.stream == .standardOutput && line.text.contains("ok") {
            sawOK = true
        }
        return sawOK
    }
}
