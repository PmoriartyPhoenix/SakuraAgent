import Testing
import Foundation
@testable import SakuraAgent

private struct StubLatestCommit: SearxngLatestCommitFetching {
    let commit: String?
    func latestCommit() async -> String? { commit }
}

struct SearxngUpgraderTests {
    private func makeInstalledPaths(recordedCommit: String?) throws -> SearxngPaths {
        let paths = SearxngPaths(root: FileManager.default.temporaryDirectory.appendingPathComponent("upgrader-\(UUID().uuidString)", isDirectory: true))
        try FileManager.default.createDirectory(at: paths.venvPythonURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: paths.venvPythonURL.path, contents: Data(), attributes: [.posixPermissions: 0o755])
        if let recordedCommit {
            try FileManager.default.createDirectory(at: paths.sourceDirectory, withIntermediateDirectories: true)
            try recordedCommit.write(to: paths.sourceVersionFile, atomically: true, encoding: .utf8)
        }
        return paths
    }

    private func upgrader(_ paths: SearxngPaths, latest: String?) -> SearxngUpgrader {
        SearxngUpgrader(paths: paths, processRunner: ScriptedProcessRunner { _ in [] }, latestCommitFetcher: StubLatestCommit(commit: latest))
    }

    @Test func aNewerUpstreamCommitIsOffered() async throws {
        let paths = try makeInstalledPaths(recordedCommit: "ac11e14c5")
        let offer = await upgrader(paths, latest: "1234abcde").availableUpgrade()
        #expect(offer == SearxngAvailableUpgrade(installedCommit: "ac11e14c5", latestCommit: "1234abcde"))
    }

    @Test func theSameCommitAtADifferentLengthIsNotAnUpgrade() async throws {
        let paths = try makeInstalledPaths(recordedCommit: "ac11e14c5")
        #expect(await upgrader(paths, latest: "ac11e14c5f0").availableUpgrade() == nil)
    }

    @Test func nothingIsOfferedWhenSearchIsNotInstalledOrTheLookupFails() async throws {
        let notInstalled = SearxngPaths(root: FileManager.default.temporaryDirectory.appendingPathComponent("upgrader-\(UUID().uuidString)"))
        #expect(await upgrader(notInstalled, latest: "1234abcde").availableUpgrade() == nil)
        let installed = try makeInstalledPaths(recordedCommit: "ac11e14c5")
        #expect(await upgrader(installed, latest: nil).availableUpgrade() == nil)
    }

    @Test func commitHashesAreValidatedBeforeTheyReachTheDownloadAddress() {
        #expect(SearxngSourceDownloader.isValidCommit("ac11e14c5"))
        #expect(SearxngSourceDownloader.isValidCommit(String(repeating: "a", count: 40)))
        #expect(!SearxngSourceDownloader.isValidCommit("abc"))
        #expect(!SearxngSourceDownloader.isValidCommit("../../evil"))
        #expect(!SearxngSourceDownloader.isValidCommit("ABCDEF123"))
        #expect(SearxngUpgrader.shortCommit("0123456789abcdef") == "012345678")
    }

    @Test func anInvalidCommitReportsAnErrorAndChangesNothing() async throws {
        let paths = try makeInstalledPaths(recordedCommit: "ac11e14c5")
        var lines: [ProcessOutputLine] = []
        for await line in upgrader(paths, latest: nil).upgrade(to: "../../evil") { lines.append(line) }
        #expect(lines.contains { $0.stream == .standardError && $0.text.contains("failed") })
        #expect(try String(contentsOf: paths.sourceVersionFile, encoding: .utf8) == "ac11e14c5")
    }

    @Test func theUpdaterRefusesAnInvalidCommit() {
        let updater = RuntimeDependencyUpdater(processRunner: ScriptedProcessRunner { _ in [] }, locateBrew: { nil }, locateNode: { nil }, locateVenvPython3: { nil })
        #expect(throws: RuntimeUpdateCommandError.disallowedName("--force")) { try updater.run(.searxngUpgrade(commit: "--force")) }
    }
}

@MainActor
struct SearchEngineUpgradeRestartTests {
    @Test func settingsUpgradeRestartsTheSearchEngineAfterUpgradingIt() async {
        let searchUpdate = RuntimeComponentUpdate(id: "searxng", title: "Search engine (SearXNG)", detail: "a → b", upgrade: .searxngUpgrade(commit: "1234abcde"))
        let updater = FakeRuntimeDependencyUpdater(updates: [searchUpdate])
        let commandRunner = AllowlistedCommandRunner(processRunner: ScriptedProcessRunner { _ in ["ok"] }, manifest: RequiredModelManifest(models: []), locateExecutable: { URL(fileURLWithPath: "/opt/homebrew/bin/\($0)") })
        var restartCount = 0
        let coordinator = UpdateCheckCoordinator(
            updateChecker: UpdateChecker(commandRunner: commandRunner, manifest: RequiredModelManifest(models: [])),
            commandRunner: commandRunner,
            ollamaRuntime: FakeOllamaRuntime(),
            manifest: RequiredModelManifest(models: []),
            runtimeUpdater: updater,
            restartSearchEngine: { restartCount += 1 }
        )
        await coordinator.checkForUpdates()
        coordinator.applyUpdates(modelNames: [])
        for _ in 0..<400 where coordinator.phase != .upToDate { try? await Task.sleep(for: .milliseconds(5)) }

        #expect(updater.ranCommands == [.searxngUpgrade(commit: "1234abcde")])
        #expect(restartCount == 1)
    }
}
