import Testing
import Foundation
@testable import SakuraAgent

struct PythonMathSolverTests {
    private func makeSolver(linesToYield: [String] = [], hangsUntilCancelled: Bool = false, timeout: Duration = .seconds(5)) -> PythonMathSolver {
        let processRunner = FakeProcessRunner(linesToYield: linesToYield, hangsUntilCancelled: hangsUntilCancelled)
        let commandRunner = PythonEnvironmentCommandRunner(
            processRunner: processRunner,
            locatePython3: { URL(fileURLWithPath: "/usr/bin/python3") },
            locateVenvPython3: { URL(fileURLWithPath: "/usr/bin/python3") }
        )
        return PythonMathSolver(commandRunner: commandRunner, timeout: timeout)
    }

    @Test func parsesASuccessfulResult() async {
        let solver = makeSolver(linesToYield: [#"{"ok": true, "result": "89"}"#])

        let outcome = await solver.solve(kind: "arithmetic", expression: "12*7+5", variable: "")

        #expect(outcome == .solved(result: "89"))
    }

    @Test func parsesAFailureResult() async {
        let solver = makeSolver(linesToYield: [#"{"ok": false, "error": "disallowed token in input"}"#])

        let outcome = await solver.solve(kind: "arithmetic", expression: "__import__('os')", variable: "")

        #expect(outcome == .failed(reason: "disallowed token in input"))
    }

    @Test func unparseableOutputFailsGracefully() async {
        let solver = makeSolver(linesToYield: ["not json at all"])

        let outcome = await solver.solve(kind: "arithmetic", expression: "1+1", variable: "")

        #expect(outcome == .failed(reason: "unparseable output"))
    }

    @Test func noOutputAtAllFailsGracefully() async {
        let solver = makeSolver(linesToYield: [])

        let outcome = await solver.solve(kind: "arithmetic", expression: "1+1", variable: "")

        #expect(outcome == .failed(reason: "unparseable output"))
    }

    @Test func aHangingProcessTimesOutRatherThanHangingForever() async {
        let solver = makeSolver(hangsUntilCancelled: true, timeout: .milliseconds(20))

        let outcome = await solver.solve(kind: "arithmetic", expression: "1+1", variable: "")

        if case .failed = outcome {
            // expected
        } else {
            Issue.record("Expected .failed, got \(outcome)")
        }
    }

    @Test func multiLineJoinsStandardOutputBeforeParsing() async {
        // A real script only ever prints one line, but this confirms the
        // collector concatenates rather than only keeping the first line.
        let solver = makeSolver(linesToYield: [#"{"ok": true, "#, #""result": "4"}"#])

        let outcome = await solver.solve(kind: "equation", expression: "2*x + 3 = 11", variable: "x")

        #expect(outcome == .solved(result: "4"))
    }
}
