import Testing
import Foundation
@testable import SakuraAgent

struct SearxngInstallationCheckerTests {
    private func makeTempPaths() -> SearxngPaths {
        SearxngPaths(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true))
    }

    private func makeExecutableVenvPython(at paths: SearxngPaths) throws {
        try FileManager.default.createDirectory(at: paths.venvPythonURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: paths.venvPythonURL.path, contents: nil)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: paths.venvPythonURL.path)
    }

    private func writeVersionFile(_ version: String, at paths: SearxngPaths) throws {
        try FileManager.default.createDirectory(at: paths.sourceDirectory, withIntermediateDirectories: true)
        try version.write(to: paths.sourceVersionFile, atomically: true, encoding: .utf8)
    }

    @Test func notInstalledWhenTheVenvPythonDoesNotExist() async throws {
        let paths = makeTempPaths()
        let commandRunner = SearxngCommandRunner(processRunner: ScriptedProcessRunner { _ in ["ok"] }, paths: paths)
        let checker = SearxngInstallationChecker(paths: paths, commandRunner: commandRunner)

        #expect(await checker.isInstalled() == false)
    }

    @Test func notInstalledWhenTheVersionFileIsMissing() async throws {
        let paths = makeTempPaths()
        try makeExecutableVenvPython(at: paths)
        let commandRunner = SearxngCommandRunner(processRunner: ScriptedProcessRunner { _ in ["ok"] }, paths: paths)
        let checker = SearxngInstallationChecker(paths: paths, commandRunner: commandRunner)

        #expect(await checker.isInstalled() == false)
    }

    @Test func notInstalledWhenTheVersionFileIsNotACommitHash() async throws {
        let paths = makeTempPaths()
        try makeExecutableVenvPython(at: paths)
        try writeVersionFile("some-other-commit", at: paths)
        let commandRunner = SearxngCommandRunner(processRunner: ScriptedProcessRunner { _ in ["ok"] }, paths: paths)
        let checker = SearxngInstallationChecker(paths: paths, commandRunner: commandRunner)

        #expect(await checker.isInstalled() == false)
    }

    @Test func aNewerUpgradedCommitCountsAsInstalled() async throws {
        let paths = makeTempPaths()
        try makeExecutableVenvPython(at: paths)
        try writeVersionFile("0123456789abcdef\n", at: paths)
        let commandRunner = SearxngCommandRunner(processRunner: ScriptedProcessRunner { _ in ["ok"] }, paths: paths)

        #expect(await SearxngInstallationChecker(paths: paths, commandRunner: commandRunner).isInstalled() == true)
    }

    @Test func installedWhenEverythingMatchesAndImportPrintsOK() async throws {
        let paths = makeTempPaths()
        try makeExecutableVenvPython(at: paths)
        try writeVersionFile(SearxngSourceDownloader.pinnedCommit, at: paths)
        let commandRunner = SearxngCommandRunner(processRunner: ScriptedProcessRunner { _ in ["ok"] }, paths: paths)
        let checker = SearxngInstallationChecker(paths: paths, commandRunner: commandRunner)

        #expect(await checker.isInstalled() == true)
    }

    @Test func notInstalledWhenTheImportCheckDoesNotPrintOK() async throws {
        let paths = makeTempPaths()
        try makeExecutableVenvPython(at: paths)
        try writeVersionFile(SearxngSourceDownloader.pinnedCommit, at: paths)
        let commandRunner = SearxngCommandRunner(processRunner: ScriptedProcessRunner { _ in ["ModuleNotFoundError"] }, paths: paths)
        let checker = SearxngInstallationChecker(paths: paths, commandRunner: commandRunner)

        #expect(await checker.isInstalled() == false)
    }
}
