import Foundation

/// Where the app's own Python virtual environment for math tooling (SymPy)
/// lives — under Application Support, like `SearxngPaths`. Everything the
/// app installs for Python goes in here, never into the system or Homebrew
/// Python (or the user's `~/Library/Python` site).
nonisolated struct PythonMathPaths: Sendable {
    let root: URL

    init(root: URL = PythonMathPaths.defaultRoot) {
        self.root = root
    }

    static var defaultRoot: URL {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("SakuraAgent/PythonMath", isDirectory: true)
    }

    var venvDirectory: URL { root.appendingPathComponent("venv", isDirectory: true) }
    var venvPythonURL: URL { venvDirectory.appendingPathComponent("bin/python3") }

    /// The venv's interpreter, or `nil` until the venv has been created.
    func locateVenvPython3() -> URL? {
        FileManager.default.isExecutableFile(atPath: venvPythonURL.path) ? venvPythonURL : nil
    }
}
