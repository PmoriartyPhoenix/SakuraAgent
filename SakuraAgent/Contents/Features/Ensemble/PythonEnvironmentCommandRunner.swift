import Foundation

/// The fixed set of python3 operations Ensemble is ever allowed to run.
/// Same philosophy as `AllowlistedCommand`: free text never reaches
/// `Process` as an executable or a shell — only `python3` itself ever
/// runs, and `solveMath`'s only dynamic input is passed as plain `argv`
/// entries to a fixed, bundled script, never shell-interpolated or
/// concatenated into Python source.
///
/// Everything except `createVirtualEnvironment` runs inside the app's own
/// venv (`PythonMathPaths`); packages are never installed into a system
/// Python.
nonisolated enum PythonEnvironmentCommand: Equatable, Sendable {
    /// `python3 -m venv <app venv>` with the system Python — the only
    /// command that uses a non-venv interpreter.
    case createVirtualEnvironment
    case checkSympyImportable
    case installSympy
    /// `kind` is `"arithmetic"` or `"equation"`; `variable` is only used
    /// for `"equation"` (empty string otherwise). The expression text can
    /// be anything — it's data passed as an argument, not code — because
    /// `math_solver.py` itself validates and restricts what it does with it.
    case solveMath(kind: String, expression: String, variable: String)

    fileprivate func arguments(venvDirectory: URL) -> [String] {
        switch self {
        case .createVirtualEnvironment:
            return ["-m", "venv", venvDirectory.path]
        case .checkSympyImportable:
            return ["-c", "import sympy"]
        case .installSympy:
            // No `--user`: inside a venv pip installs into the venv itself.
            return ["-m", "pip", "install", "sympy"]
        case .solveMath(let kind, let expression, let variable):
            return [PythonEnvironmentCommandRunner.mathSolverScriptPath, kind, expression, variable]
        }
    }
}

nonisolated enum PythonEnvironmentCommandError: Error, Equatable {
    case python3NotFound
    case mathSolverScriptNotFound
    /// The app's math venv hasn't been created yet.
    case virtualEnvironmentNotFound
}

/// Runs only the fixed `PythonEnvironmentCommand` cases against the
/// system's `python3`, resolving it to an absolute path and never invoking
/// a shell — the `AllowlistedCommandRunner` pattern, applied to Python
/// tooling instead of `brew`/`ollama`.
nonisolated struct PythonEnvironmentCommandRunner {
    /// The bundled, fixed solver script — the only Python source ever
    /// executed. Resolved once; a missing resource is a packaging bug, not
    /// a runtime condition callers need to handle per-call.
    static let mathSolverScriptPath: String = {
        Bundle.main.path(forResource: "math_solver", ofType: "py") ?? ""
    }()

    private let processRunner: any ProcessRunner
    private let locatePython3: @Sendable () -> URL?
    private let locateVenvPython3: @Sendable () -> URL?
    private let venvDirectory: URL

    /// - Parameters:
    ///   - locatePython3: the system Python, used only to create the venv.
    ///   - locateVenvPython3: the venv's interpreter, used for everything else.
    init(
        processRunner: any ProcessRunner,
        locatePython3: @escaping @Sendable () -> URL? = PythonEnvironmentCommandRunner.defaultLocatePython3,
        mathPaths: PythonMathPaths = PythonMathPaths(),
        locateVenvPython3: (@Sendable () -> URL?)? = nil
    ) {
        self.processRunner = processRunner
        self.locatePython3 = locatePython3
        self.locateVenvPython3 = locateVenvPython3 ?? { mathPaths.locateVenvPython3() }
        self.venvDirectory = mathPaths.venvDirectory
    }

    /// `true` once the app's venv exists, i.e. `.installSympy` can run
    /// without `.createVirtualEnvironment` first.
    var hasVirtualEnvironment: Bool { locateVenvPython3() != nil }

    func run(_ command: PythonEnvironmentCommand) throws -> AsyncStream<ProcessOutputLine> {
        if case .solveMath = command, Self.mathSolverScriptPath.isEmpty {
            throw PythonEnvironmentCommandError.mathSolverScriptNotFound
        }
        let interpreterURL: URL
        if case .createVirtualEnvironment = command {
            guard let python3URL = locatePython3() else { throw PythonEnvironmentCommandError.python3NotFound }
            interpreterURL = python3URL
        } else {
            guard let venvPython3URL = locateVenvPython3() else { throw PythonEnvironmentCommandError.virtualEnvironmentNotFound }
            interpreterURL = venvPython3URL
        }
        return processRunner.run(executableURL: interpreterURL, arguments: command.arguments(venvDirectory: venvDirectory))
    }

    /// Checks the standard locations for `python3` on macOS: the system
    /// one (ships with Xcode Command Line Tools) and both Homebrew
    /// prefixes, same lookup style as `AllowlistedCommandRunner.defaultLocateExecutable`.
    static func defaultLocatePython3() -> URL? {
        let candidates = [
            "/usr/bin/python3",
            "/opt/homebrew/bin/python3",
            "/usr/local/bin/python3",
        ]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        return nil
    }
}
