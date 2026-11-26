import Testing
import Foundation
@testable import SakuraAgent

struct SympyAvailabilityCheckerTests {
    private func makeChecker(stderrLines: [String] = []) -> SympyAvailabilityChecker {
        let lines = stderrLines.map { ProcessOutputLine(stream: .standardError, text: $0) }
        let processRunner = StreamTaggedFakeProcessRunner(linesToYield: lines)
        let commandRunner = PythonEnvironmentCommandRunner(
            processRunner: processRunner,
            locatePython3: { URL(fileURLWithPath: "/usr/bin/python3") },
            locateVenvPython3: { URL(fileURLWithPath: "/usr/bin/python3") }
        )
        return SympyAvailabilityChecker(commandRunner: commandRunner)
    }

    @Test func noStderrOutputMeansAvailable() async {
        let checker = makeChecker()
        #expect(await checker.isSympyAvailable())
    }

    @Test func anyStderrOutputMeansNotAvailable() async {
        let checker = makeChecker(stderrLines: ["Traceback (most recent call last):", "ModuleNotFoundError: No module named 'sympy'"])
        #expect(!(await checker.isSympyAvailable()))
    }

    @Test func missingPython3MeansNotAvailable() async {
        let commandRunner = PythonEnvironmentCommandRunner(
            processRunner: StreamTaggedFakeProcessRunner(),
            locatePython3: { nil },
            locateVenvPython3: { nil }
        )
        let checker = SympyAvailabilityChecker(commandRunner: commandRunner)
        #expect(!(await checker.isSympyAvailable()))
    }
}
