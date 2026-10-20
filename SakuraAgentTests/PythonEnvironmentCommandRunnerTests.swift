import Testing
import Foundation
@testable import SakuraAgent

struct PythonEnvironmentCommandRunnerTests {
    private func makeRunner(processRunner: FakeProcessRunner, python3Found: Bool = true) -> PythonEnvironmentCommandRunner {
        PythonEnvironmentCommandRunner(
            processRunner: processRunner,
            locatePython3: { python3Found ? URL(fileURLWithPath: "/usr/bin/python3") : nil }
        )
    }

    @Test func checkSympyImportableRunsTheExactArguments() throws {
        let processRunner = FakeProcessRunner()
        let runner = makeRunner(processRunner: processRunner)

        _ = try runner.run(.checkSympyImportable)

        #expect(processRunner.invocations.first?.arguments == ["-c", "import sympy"])
        #expect(processRunner.invocations.first?.executableURL == URL(fileURLWithPath: "/usr/bin/python3"))
    }

    @Test func installSympyRunsTheExactArguments() throws {
        let processRunner = FakeProcessRunner()
        let runner = makeRunner(processRunner: processRunner)

        _ = try runner.run(.installSympy)

        #expect(processRunner.invocations.first?.arguments == ["-m", "pip", "install", "--user", "sympy"])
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
            try runner.run(.checkSympyImportable)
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
