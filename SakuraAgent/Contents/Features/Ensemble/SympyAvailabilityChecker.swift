import Foundation

/// Checks whether `sympy` is importable by the system's `python3`, via
/// `python3 -c "import sympy"` — prints nothing on success, a traceback on
/// stderr on failure. Used by both the splash-screen startup check and
/// Settings' read-only "Math Tools" row.
nonisolated struct SympyAvailabilityChecker {
    private let commandRunner: PythonEnvironmentCommandRunner

    init(commandRunner: PythonEnvironmentCommandRunner = PythonEnvironmentCommandRunner(processRunner: FoundationProcessRunner())) {
        self.commandRunner = commandRunner
    }

    /// Never throws — python3 not being found, or sympy not being
    /// importable, both just mean `false`.
    func isSympyAvailable() async -> Bool {
        guard let stream = try? commandRunner.run(.checkSympyImportable) else { return false }
        for await line in stream where line.stream == .standardError {
            return false
        }
        return true
    }
}
