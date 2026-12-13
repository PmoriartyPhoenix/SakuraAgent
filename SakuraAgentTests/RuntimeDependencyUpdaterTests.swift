import Testing
import Foundation
@testable import SakuraAgent

/// A `RuntimeDependencyUpdating` that never touches Homebrew, pip or npm.
final class FakeRuntimeDependencyUpdater: RuntimeDependencyUpdating, @unchecked Sendable {
    private let lock = NSLock()
    private var _ranCommands: [RuntimeUpdateCommand] = []
    var ranCommands: [RuntimeUpdateCommand] { lock.lock(); defer { lock.unlock() }; return _ranCommands }
    let updates: [RuntimeComponentUpdate]

    init(updates: [RuntimeComponentUpdate]) { self.updates = updates }

    func checkForUpdates() async -> [RuntimeComponentUpdate] { updates }

    func run(_ command: RuntimeUpdateCommand) throws -> AsyncStream<ProcessOutputLine> {
        lock.lock(); _ranCommands.append(command); lock.unlock()
        return AsyncStream { continuation in
            continuation.yield(ProcessOutputLine(stream: .standardOutput, text: "ran"))
            continuation.finish()
        }
    }
}

private struct FakeSearxngLatestCommitFetcher: SearxngLatestCommitFetching {
    let commit: String?
    func latestCommit() async -> String? { commit }
}

struct RuntimeDependencyUpdaterTests {
    // MARK: - Parsing

    @Test func onlyNodeAndVersionedPythonAreUpgradableFormulae() {
        let lines = ["ada-url", "node", " python@3.13 ", "python@3.9", "python", "node@20", "ollama"]
        #expect(RuntimeDependencyUpdater.runtimeFormulae(fromBrewOutdated: lines) == ["node", "python@3.13", "python@3.9"])
    }

    @Test func packageNamesThatCouldBeFlagsAreRejected() {
        #expect(RuntimeDependencyUpdater.isSafePackageName("sympy"))
        #expect(RuntimeDependencyUpdater.isSafePackageName("typing-extensions"))
        #expect(!RuntimeDependencyUpdater.isSafePackageName("--index-url=evil"))
        #expect(!RuntimeDependencyUpdater.isSafePackageName("-e"))
        #expect(!RuntimeDependencyUpdater.isSafePackageName("a b"))
    }

    @Test func parsesPipOutdatedJSON() {
        let json = #"[{"name":"sympy","version":"1.12","latest_version":"1.13","latest_filetype":"wheel"},{"name":"--bad","version":"1","latest_version":"2"}]"#
        #expect(RuntimeDependencyUpdater.packageChanges(fromPipJSON: json) == [.init(name: "sympy", current: "1.12", latest: "1.13")])
        #expect(RuntimeDependencyUpdater.packageChanges(fromPipJSON: "not json").isEmpty)
    }

    @Test func parsesNpmOutdatedJSONAndIgnoresUpToDatePackages() {
        let json = #"{"mathsteps":{"current":"0.2.0","wanted":"0.2.0","latest":"0.3.0"},"same":{"current":"1.0.0","latest":"1.0.0"}}"#
        #expect(RuntimeDependencyUpdater.npmChanges(fromNpmJSON: json) == [.init(name: "mathsteps", current: "0.2.0", latest: "0.3.0")])
        #expect(RuntimeDependencyUpdater.npmChanges(fromNpmJSON: "{}").isEmpty)
        #expect(RuntimeDependencyUpdater.npmChanges(fromNpmJSON: "").isEmpty)
    }

    // MARK: - Commands

    private func makeUpdater(
        script: @escaping @Sendable ([String]) -> [String] = { _ in [] },
        brew: URL? = URL(fileURLWithPath: "/opt/homebrew/bin/brew"),
        node: URL? = nil,
        python: URL? = URL(fileURLWithPath: "/usr/bin/python3"),
        searxngRoot: URL = FileManager.default.temporaryDirectory.appendingPathComponent("updater-\(UUID().uuidString)"),
        latestSearxngCommit: String? = nil
    ) -> (RuntimeDependencyUpdater, ScriptedProcessRunner) {
        let runner = ScriptedProcessRunner(script: script)
        let updater = RuntimeDependencyUpdater(
            processRunner: runner,
            searxngPaths: SearxngPaths(root: searxngRoot),
            mathStepsPaths: MathStepsPaths(root: URL(fileURLWithPath: "/tmp/updater-mathsteps")),
            locateBrew: { brew },
            locateNode: { node },
            locateVenvPython3: { python },
            searxngUpgrader: SearxngUpgrader(
                paths: SearxngPaths(root: searxngRoot),
                processRunner: runner,
                latestCommitFetcher: FakeSearxngLatestCommitFetcher(commit: latestSearxngCommit)
            )
        )
        return (updater, runner)
    }

    private func drain(_ stream: AsyncStream<ProcessOutputLine>) async { for await _ in stream {} }

    @Test func brewUpgradeOnlyRunsForAllowedFormulae() async throws {
        let (updater, runner) = makeUpdater()
        await drain(try updater.run(.brewUpgrade(formula: "node")))
        await drain(try updater.run(.brewUpgrade(formula: "python@3.13")))
        #expect(runner.invocations == [["upgrade", "node"], ["upgrade", "python@3.13"]])
        #expect(throws: RuntimeUpdateCommandError.disallowedName("rm -rf")) { try updater.run(.brewUpgrade(formula: "rm -rf")) }
        #expect(throws: RuntimeUpdateCommandError.disallowedName("--force")) { try updater.run(.brewUpgrade(formula: "--force")) }
    }

    @Test func missingToolsThrowInsteadOfRunning() {
        let (noBrew, _) = makeUpdater(brew: nil)
        #expect(throws: RuntimeUpdateCommandError.toolNotFound("brew")) { try noBrew.run(.brewOutdatedFormulae) }
        let (noPython, _) = makeUpdater(python: nil)
        #expect(throws: RuntimeUpdateCommandError.toolNotFound("python3")) { try noPython.run(.pipUpgradeSympy) }
        let (noNode, _) = makeUpdater(node: nil)
        #expect(throws: RuntimeUpdateCommandError.toolNotFound("node")) { try noNode.run(.npmOutdatedMathsteps) }
        let (noVenv, _) = makeUpdater()
        #expect(throws: RuntimeUpdateCommandError.toolNotFound("search venv")) { try noVenv.run(.pipOutdatedInSearchVenv) }
    }

    @Test func sympyUpgradeInstallsIntoTheVenvOnly() async throws {
        let (updater, runner) = makeUpdater()
        await drain(try updater.run(.pipUpgradeSympy))
        #expect(runner.invocations == [["-m", "pip", "install", "--upgrade", "sympy"]])
    }

    @Test func mathstepsUpgradeRunsNpmThroughNodeIntoTheAppDirectory() async throws {
        let prefix = FileManager.default.temporaryDirectory.appendingPathComponent("npm-prefix-\(UUID().uuidString)")
        let npmCLI = prefix.appendingPathComponent("lib/node_modules/npm/bin/npm-cli.js")
        try FileManager.default.createDirectory(at: npmCLI.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: npmCLI.path, contents: Data())
        defer { try? FileManager.default.removeItem(at: prefix) }

        let (updater, runner) = makeUpdater(node: prefix.appendingPathComponent("bin/node"))
        await drain(try updater.run(.npmUpgradeMathsteps))
        let arguments = try #require(runner.invocations.first)
        #expect(arguments.first == npmCLI.path)
        #expect(arguments.contains("/tmp/updater-mathsteps"))
        #expect(arguments.last == "\(NodeCommandRunner.mathstepsPackageSpecifier)@latest")
    }

    // MARK: - Checking

    @Test func reportsNodePythonSympyMathstepsAndTheSearchEngine() async throws {
        // A fake installed search engine, recorded at an older commit than the newest one.
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("updater-venv-\(UUID().uuidString)")
        let searxngPaths = SearxngPaths(root: root)
        try FileManager.default.createDirectory(at: searxngPaths.venvPythonURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: searxngPaths.venvPythonURL.path, contents: Data(), attributes: [.posixPermissions: 0o755])
        try FileManager.default.createDirectory(at: searxngPaths.sourceDirectory, withIntermediateDirectories: true)
        try "ac11e14c5".write(to: searxngPaths.sourceVersionFile, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: root) }

        let prefix = FileManager.default.temporaryDirectory.appendingPathComponent("npm-prefix-\(UUID().uuidString)")
        let npmCLI = prefix.appendingPathComponent("lib/node_modules/npm/bin/npm-cli.js")
        try FileManager.default.createDirectory(at: npmCLI.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: npmCLI.path, contents: Data())
        defer { try? FileManager.default.removeItem(at: prefix) }

        let (updater, _) = makeUpdater(script: { arguments in
            if arguments.first == "outdated" { return ["node", "python@3.13", "ollama"] }
            if arguments.contains("--outdated") && arguments.contains("pip") { return [#"[{"name":"sympy","version":"1.12","latest_version":"1.13"},{"name":"requests","version":"1","latest_version":"2"}]"#] }
            if arguments.contains("--json") { return [#"{"mathsteps":{"current":"0.2.0","latest":"0.3.0"}}"#] }
            if arguments.first == "list" { return [#"[{"name":"flask","version":"3.0","latest_version":"3.1"}]"#] }
            return []
        }, node: prefix.appendingPathComponent("bin/node"), searxngRoot: root, latestSearxngCommit: "1234abcde")

        let updates = await updater.checkForUpdates()

        #expect(updates.map(\.id) == ["brew.node", "brew.python@3.13", "pip.sympy", "npm.mathsteps", "searxng"])
        #expect(updates.first { $0.id == "pip.sympy" }?.detail == "sympy 1.12 → 1.13")
        #expect(updates.first { $0.id == "brew.node" }?.upgrade == .brewUpgrade(formula: "node"))
        // The search engine is upgraded as a whole, to the newest commit, with its packages.
        #expect(updates.first { $0.id == "searxng" }?.upgrade == .searxngUpgrade(commit: "1234abcde"))
        #expect(updates.first { $0.id == "searxng" }?.detail == "ac11e14c5 → 1234abcde, with its packages")
    }

    /// Regression: SymPy pins `mpmath<1.4`, so `pip install --upgrade sympy`
    /// never moves mpmath to pip's reported "latest". Offering mpmath made the
    /// same upgrade reappear at every launch.
    @Test func mpmathAloneIsNeverOfferedAsAnUpgrade() async {
        let (updater, _) = makeUpdater(script: { arguments in
            if arguments.contains("--outdated") && arguments.contains("pip") { return [#"[{"name":"mpmath","version":"1.3.0","latest_version":"1.4.1"}]"#] }
            return []
        })
        #expect(await updater.checkForUpdates().isEmpty)
    }

    @Test func nothingInstalledMeansNothingToReport() async {
        let (updater, _) = makeUpdater(brew: nil, node: nil, python: nil)
        #expect(await updater.checkForUpdates().isEmpty)
    }
}
