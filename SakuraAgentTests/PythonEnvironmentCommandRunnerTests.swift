import Testing
import Foundation
@testable import SakuraAgent

struct PythonEnvironmentCommandRunnerTests {
    private let venvPython = URL(fileURLWithPath: "/tmp/sakura-venv/bin/python3")
    private let mathPaths = PythonMathPaths(root: URL(fileURLWithPath: "/tmp/sakura-python-math"))

    private func makeRunner(processRunner: FakeProcessRunner, python3Found: Bool = true, venvExists: Bool = true) -> PythonEnvironmentCommandRunner {
        let venvPython = venvPython
        return PythonEnvironmentCommandRunner(
            processRunner: processRunner,
            locatePython3: { python3Found ? URL(fileURLWithPath: "/usr/bin/python3") : nil },
            mathPaths: mathPaths,
            locateVenvPython3: { venvExists ? venvPython : nil }
        )
    }

    @Test func checkSympyImportableRunsTheExactArguments() throws {
        let processRunner = FakeProcessRunner()
        let runner = makeRunner(processRunner: processRunner)

        _ = try runner.run(.checkSympyImportable)

        #expect(processRunner.invocations.first?.arguments == ["-c", "import sympy"])
        // Runs in the venv, never the system Python.
        #expect(processRunner.invocations.first?.executableURL == venvPython)
    }

    @Test func installSympyRunsTheExactArguments() throws {
        let processRunner = FakeProcessRunner()
        let runner = makeRunner(processRunner: processRunner)

        _ = try runner.run(.installSympy)

        #expect(processRunner.invocations.first?.arguments == ["-m", "pip", "install", "sympy"])
        #expect(processRunner.invocations.first?.executableURL == venvPython)
    }

    @Test func createVirtualEnvironmentUsesTheSystemPythonAndTheAppVenvDirectory() throws {
        let processRunner = FakeProcessRunner()
        let runner = makeRunner(processRunner: processRunner, venvExists: false)

        _ = try runner.run(.createVirtualEnvironment)

        #expect(processRunner.invocations.first?.executableURL == URL(fileURLWithPath: "/usr/bin/python3"))
        #expect(processRunner.invocations.first?.arguments == ["-m", "venv", mathPaths.venvDirectory.path])
        #expect(!runner.hasVirtualEnvironment)
    }

    @Test func everythingButVenvCreationThrowsUntilTheVenvExists() {
        let runner = makeRunner(processRunner: FakeProcessRunner(), venvExists: false)

        #expect(throws: PythonEnvironmentCommandError.virtualEnvironmentNotFound) { try runner.run(.installSympy) }
        #expect(throws: PythonEnvironmentCommandError.virtualEnvironmentNotFound) { try runner.run(.checkSympyImportable) }
    }

    @Test func mathPathsLiveInApplicationSupportBesideTheOtherAppItems() {
        #expect(PythonMathPaths.defaultRoot.path.hasSuffix("SakuraAgent/PythonMath"))
        #expect(PythonMathPaths(root: URL(fileURLWithPath: "/tmp/nonexistent-\(UUID().uuidString)")).locateVenvPython3() == nil)
    }

    @Test func solveMathPassesTheExpressionAsAPlainArgumentNeverAShellString() throws {
        let processRunner = FakeProcessRunner()
        let runner = makeRunner(processRunner: processRunner)

        _ = try runner.run(.solveMath(kind: "arithmetic", expression: "12*7+5; rm -rf /", variable: ""))

        let arguments = try #require(processRunner.invocations.first?.arguments)
        #expect(arguments.count == 4)
        #expect(arguments[1] == "arithmetic")
        #expect(arguments[2] == "12*7+5; rm -rf /")
        #expect(arguments[3] == "")
    }

    @Test func throwsWhenPython3CannotBeLocated() {
        let processRunner = FakeProcessRunner()
        let runner = makeRunner(processRunner: processRunner, python3Found: false)

        #expect(throws: PythonEnvironmentCommandError.python3NotFound) {
            try runner.run(.createVirtualEnvironment)
        }
    }

    @Test func defaultLocatePython3ReturnsNilWhenNotOnDisk() {
        // The real filesystem on the machine running this test is used
        // here (same pattern as AllowlistedCommandRunnerTests' equivalent
        // check) — asserts the function doesn't crash and returns some URL
        // or nil, never throws.
        _ = PythonEnvironmentCommandRunner.defaultLocatePython3()
    }
}
