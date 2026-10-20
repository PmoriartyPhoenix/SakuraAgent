import Foundation

/// What `math_solver.py` reported, after JSON-decoding its one stdout
/// line.
nonisolated enum MathSolverOutcome: Equatable, Sendable {
    case solved(result: String)
    case failed(reason: String)
}

private nonisolated struct MathSolverReply: Decodable {
    let ok: Bool
    let result: String?
    let error: String?
}

/// Runs `math_solver.py` through `PythonEnvironmentCommandRunner` and
/// parses its JSON reply — the only place that knows the script's output
/// shape. Enforces a wall-clock timeout from the Swift side (the script
/// itself has no timeout) by cancelling the collecting `Task`, which stops
/// the underlying `AsyncStream` and lets `FoundationProcessRunner` terminate
/// the process, the same cooperative-cancellation pattern `StartupCoordinator`
/// already uses for Cancel buttons.
nonisolated struct PythonMathSolver {
    private let commandRunner: PythonEnvironmentCommandRunner
    private let timeout: Duration

    init(
        commandRunner: PythonEnvironmentCommandRunner,
        timeout: Duration = .seconds(5)
    ) {
        self.commandRunner = commandRunner
        self.timeout = timeout
    }

    /// `kind` is `"arithmetic"` or `"equation"`; `variable` is ignored for
    /// arithmetic. Never throws — a process-launch failure, a timeout, or
    /// an unparseable reply all surface as `.failed(reason:)` so callers
    /// always get a value to fall back from.
    func solve(kind: String, expression: String, variable: String) async -> MathSolverOutcome {
        let collectingTask = Task { () -> MathSolverOutcome in
            var standardOutput = ""
            do {
                for await line in try commandRunner.run(.solveMath(kind: kind, expression: expression, variable: variable)) {
                    try Task.checkCancellation()
                    if line.stream == .standardOutput {
                        standardOutput += line.text
                    }
                }
            } catch {
                return .failed(reason: "\(error)")
            }
            return Self.parse(standardOutput)
        }

        let timeoutTask = Task {
            try? await Task.sleep(for: timeout)
            collectingTask.cancel()
        }
        let outcome = await collectingTask.value
        timeoutTask.cancel()
        return outcome
    }

    private static func parse(_ standardOutput: String) -> MathSolverOutcome {
        guard
            let data = standardOutput.data(using: .utf8),
            let reply = try? JSONDecoder().decode(MathSolverReply.self, from: data)
        else {
            return .failed(reason: "unparseable output")
        }
        if reply.ok, let result = reply.result {
            return .solved(result: result)
        }
        return .failed(reason: reply.error ?? "unknown error")
    }
}
