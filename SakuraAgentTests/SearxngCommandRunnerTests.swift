import Testing
import Foundation
@testable import SakuraAgent

struct SearxngCommandRunnerTests {
    private func makeTempPaths() -> SearxngPaths {
        SearxngPaths(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true))
    }

    private func makeExecutableFile(at url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: url.path, contents: nil)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }

    @Test func checkPythonVersionRunsTheLocatedPython3() throws {
        let paths = makeTempPaths()
        let processRunner = FakeProcessRunner()
        let pythonURL = URL(fileURLWithPath: "/usr/bin/python3")
        let runner = SearxngCommandRunner(processRunner: processRunner, paths: paths, locateSystemPython3: { pythonURL })

        _ = try runner.run(.checkPythonVersion)

        #expect(processRunner.invocations == [FakeProcessRunner.Invocation(executableURL: pythonURL, arguments: ["-c", "import sys; print('ok' if sys.version_info >= (3, 10) else 'too_old')"])])
    }

    @Test func checkPythonVersionThrowsWhenNoPython3IsFound() {
        let paths = makeTempPaths()
        let runner = SearxngCommandRunner(processRunner: FakeProcessRunner(), paths: paths, locateSystemPython3: { nil })

        #expect(throws: SearxngCommandError.python3NotFound) {
            _ = try runner.run(.checkPythonVersion)
        }
    }

    @Test func installHomebrewPythonRunsBrewInstall() throws {
        let paths = makeTempPaths()
        let processRunner = FakeProcessRunner()
        let brewURL = URL(fileURLWithPath: "/opt/homebrew/bin/brew")
        let runner = SearxngCommandRunner(processRunner: processRunner, paths: paths, locateBrew: { brewURL })

        _ = try runner.run(.installHomebrewPython)

        #expect(processRunner.invocations == [FakeProcessRunner.Invocation(executableURL: brewURL, arguments: ["install", "python@3.13"])])
    }

    @Test func extractSourceRunsTarIntoTheSourceDirectory() throws {
        let paths = makeTempPaths()
        let processRunner = FakeProcessRunner()
        let runner = SearxngCommandRunner(processRunner: processRunner, paths: paths)
        let tarball = URL(fileURLWithPath: "/tmp/searxng.tar.gz")

        _ = try runner.run(.extractSource(tarballURL: tarball))

        #expect(processRunner.invocations == [FakeProcessRunner.Invocation(
            executableURL: URL(fileURLWithPath: "/usr/bin/tar"),
            arguments: ["-xzf", tarball.path, "-C", paths.sourceDirectory.path, "--strip-components", "1"]
        )])
    }

    @Test func createVenvRunsPython3DashMVenv() throws {
        let paths = makeTempPaths()
        let processRunner = FakeProcessRunner()
        let pythonURL = URL(fileURLWithPath: "/usr/bin/python3")
        let runner = SearxngCommandRunner(processRunner: processRunner, paths: paths, locateSystemPython3: { pythonURL })

        _ = try runner.run(.createVenv)

        #expect(processRunner.invocations == [FakeProcessRunner.Invocation(executableURL: pythonURL, arguments: ["-m", "venv", paths.venvDirectory.path])])
    }

    @Test func installBuildToolsThrowsWhenTheVenvDoesNotExistYet() {
        let paths = makeTempPaths()
        let runner = SearxngCommandRunner(processRunner: FakeProcessRunner(), paths: paths)

        #expect(throws: SearxngCommandError.venvNotFound) {
            _ = try runner.run(.installBuildTools)
        }
    }

    @Test func installBuildToolsRunsTheVenvsPipWithTheExpectedPackages() throws {
        let paths = makeTempPaths()
        try makeExecutableFile(at: paths.venvPipURL)
        let processRunner = FakeProcessRunner()
        let runner = SearxngCommandRunner(processRunner: processRunner, paths: paths)

        _ = try runner.run(.installBuildTools)

        #expect(processRunner.invocations == [FakeProcessRunner.Invocation(
            executableURL: paths.venvPipURL,
            arguments: ["install", "-U", "pip", "setuptools", "wheel", "pyyaml", "msgspec", "typing-extensions", "pybind11"]
        )])
    }

    @Test func installSearxngRunsPipInstallEditable() throws {
        let paths = makeTempPaths()
        try makeExecutableFile(at: paths.venvPipURL)
        let processRunner = FakeProcessRunner()
        let runner = SearxngCommandRunner(processRunner: processRunner, paths: paths)

        _ = try runner.run(.installSearxng)

        #expect(processRunner.invocations == [FakeProcessRunner.Invocation(
            executableURL: paths.venvPipURL,
            arguments: ["install", "--use-pep517", "--no-build-isolation", "-e", paths.sourceDirectory.path]
        )])
    }

    @Test func checkSearxngImportableThrowsWhenTheVenvPythonIsMissing() {
        let paths = makeTempPaths()
        let runner = SearxngCommandRunner(processRunner: FakeProcessRunner(), paths: paths)

        #expect(throws: SearxngCommandError.venvNotFound) {
            _ = try runner.run(.checkSearxngImportable)
        }
    }
}
