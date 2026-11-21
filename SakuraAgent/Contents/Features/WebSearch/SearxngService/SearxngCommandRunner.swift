import Foundation

/// The fixed set of operations the app is ever allowed to run while
/// installing its private SearXNG instance. Same allowlist philosophy as
/// `AllowlistedCommand`/`PythonEnvironmentCommand`: no shell, no
/// user-controlled executables, only fixed commands against fixed,
/// app-owned paths.
nonisolated enum SearxngCommand: Equatable, Sendable {
    /// `python3 -c "..."`, printing `"ok"` on stdout if the system's python3
    /// is new enough for SearXNG (3.10+); `ProcessRunner` can't report exit
    /// codes, so success is read from stdout content, same as
    /// `SympyAvailabilityChecker`.
    case checkPythonVersion
    /// `brew install python@3.13`, offered only if `checkPythonVersion`
    /// fails or no python3 is found at all.
    case installHomebrewPython
    case extractSource(tarballURL: URL)
    case createVenv
    case installBuildTools
    case installSearxng
    case checkSearxngImportable
}

nonisolated enum SearxngCommandError: Error, Equatable {
    case python3NotFound
    case homebrewNotFound
    case venvNotFound
}

/// Runs `SearxngCommand`s against the system's `python3` and this app's own
/// venv under `SearxngPaths`, the same shape as `PythonEnvironmentCommandRunner`
/// but for provisioning SearXNG itself rather than sympy.
nonisolated struct SearxngCommandRunner: Sendable {
    private let processRunner: any ProcessRunner
    private let paths: SearxngPaths
    private let locateSystemPython3: @Sendable () -> URL?
    private let locateBrew: @Sendable () -> URL?

    init(
        processRunner: any ProcessRunner,
        paths: SearxngPaths,
        locateSystemPython3: @escaping @Sendable () -> URL? = SearxngCommandRunner.defaultLocateSystemPython3,
        locateBrew: @escaping @Sendable () -> URL? = { AllowlistedCommandRunner.defaultLocateExecutable("brew") }
    ) {
        self.processRunner = processRunner
        self.paths = paths
        self.locateSystemPython3 = locateSystemPython3
        self.locateBrew = locateBrew
    }

    /// Whether Homebrew is present, so the UI can offer (or not offer) the
    /// "install Python with Homebrew" button.
    var isHomebrewAvailable: Bool { locateBrew() != nil }

    func run(_ command: SearxngCommand) throws -> AsyncStream<ProcessOutputLine> {
        switch command {
        case .checkPythonVersion:
            guard let python3 = locateSystemPython3() else { throw SearxngCommandError.python3NotFound }
            return processRunner.run(
                executableURL: python3,
                arguments: ["-c", "import sys; print('ok' if sys.version_info >= (3, 10) else 'too_old')"]
            )
        case .installHomebrewPython:
            guard let brew = locateBrew() else { throw SearxngCommandError.homebrewNotFound }
            return processRunner.run(executableURL: brew, arguments: ["install", "python@3.13"])
        case .extractSource(let tarballURL):
            return processRunner.run(
                executableURL: URL(fileURLWithPath: "/usr/bin/tar"),
                arguments: ["-xzf", tarballURL.path, "-C", paths.sourceDirectory.path, "--strip-components", "1"]
            )
        case .createVenv:
            guard let python3 = locateSystemPython3() else { throw SearxngCommandError.python3NotFound }
            return processRunner.run(executableURL: python3, arguments: ["-m", "venv", paths.venvDirectory.path])
        case .installBuildTools:
            guard FileManager.default.isExecutableFile(atPath: paths.venvPipURL.path) else { throw SearxngCommandError.venvNotFound }
            return processRunner.run(
                executableURL: paths.venvPipURL,
                arguments: ["install", "-U", "pip", "setuptools", "wheel", "pyyaml", "msgspec", "typing-extensions", "pybind11"]
            )
        case .installSearxng:
            guard FileManager.default.isExecutableFile(atPath: paths.venvPipURL.path) else { throw SearxngCommandError.venvNotFound }
            return processRunner.run(
                executableURL: paths.venvPipURL,
                arguments: ["install", "--use-pep517", "--no-build-isolation", "-e", paths.sourceDirectory.path]
            )
        case .checkSearxngImportable:
            guard FileManager.default.isExecutableFile(atPath: paths.venvPythonURL.path) else { throw SearxngCommandError.venvNotFound }
            return processRunner.run(executableURL: paths.venvPythonURL, arguments: ["-c", "import searx; print('ok')"])
        }
    }

    /// Prefers Homebrew's python3 over the Command Line Tools' stub at
    /// `/usr/bin/python3`, which on many machines is still 3.9 — too old
    /// for current SearXNG. `PythonEnvironmentCommandRunner` (used for
    /// sympy) checks the opposite order, since any python3 is fine there.
    static func defaultLocateSystemPython3() -> URL? {
        let candidates = ["/opt/homebrew/bin/python3", "/usr/local/bin/python3", "/usr/bin/python3"]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        return nil
    }
}
