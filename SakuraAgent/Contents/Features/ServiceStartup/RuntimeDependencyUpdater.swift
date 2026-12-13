import Foundation

/// One runtime dependency (Node, Python, a package) with a newer version
/// available. `upgrade` is `nil` for components the app deliberately does
/// not upgrade on its own (see `RuntimeDependencyUpdater.checkForUpdates`).
nonisolated struct RuntimeComponentUpdate: Equatable, Sendable, Identifiable {
    let id: String
    /// Short name for the UI, e.g. "Node.js".
    let title: String
    /// What changes, e.g. "mathsteps 0.2.0 → 0.3.0".
    let detail: String
    let upgrade: RuntimeUpdateCommand?
}

/// The fixed set of check and upgrade operations for runtime dependencies.
/// Same allowlist philosophy as `AllowlistedCommand`: only these shapes ever
/// reach `Process`, with absolute executable paths, no shell, and every
/// dynamic name validated by `RuntimeDependencyUpdater.isSafePackageName`.
nonisolated enum RuntimeUpdateCommand: Equatable, Sendable {
    // Checks (read-only).
    case brewOutdatedFormulae
    case pipOutdatedInSearchVenv
    case pipOutdatedForSympy
    case npmOutdatedMathsteps
    // Upgrades.
    /// `brew upgrade <formula>`; the formula is `node` or `python@3.x`.
    case brewUpgrade(formula: String)
    case pipUpgradeSympy
    case npmUpgradeMathsteps
    /// Moves the private search engine to `commit` (a git hash), with its packages.
    case searxngUpgrade(commit: String)
}

nonisolated enum RuntimeUpdateCommandError: Error, Equatable {
    case toolNotFound(String)
    case disallowedName(String)
}

/// Anything that can look for runtime-dependency updates and run an upgrade;
/// `StartupCoordinator` and `UpdateCheckCoordinator` depend on this so tests
/// never touch Homebrew, pip or npm.
nonisolated protocol RuntimeDependencyUpdating: Sendable {
    func checkForUpdates() async -> [RuntimeComponentUpdate]
    func run(_ command: RuntimeUpdateCommand) throws -> AsyncStream<ProcessOutputLine>
}

/// Checks Node, Python, SymPy, mathsteps and SearXNG's Python packages for
/// updates, and runs the upgrades the user confirms. Best effort: a tool that
/// isn't installed, or a check that fails (offline), just contributes nothing.
nonisolated struct RuntimeDependencyUpdater: RuntimeDependencyUpdating {
    private let processRunner: any ProcessRunner
    private let searxngPaths: SearxngPaths
    private let mathStepsPaths: MathStepsPaths
    private let locateBrew: @Sendable () -> URL?
    private let locateNode: @Sendable () -> URL?
    private let locateVenvPython3: @Sendable () -> URL?
    private let searxngUpgrader: SearxngUpgrader

    init(
        processRunner: any ProcessRunner = FoundationProcessRunner(),
        searxngPaths: SearxngPaths = SearxngPaths(),
        mathStepsPaths: MathStepsPaths = MathStepsPaths(),
        locateBrew: @escaping @Sendable () -> URL? = { AllowlistedCommandRunner.defaultLocateExecutable("brew") },
        locateNode: @escaping @Sendable () -> URL? = NodeCommandRunner.defaultLocateNode,
        locateVenvPython3: @escaping @Sendable () -> URL? = { PythonMathPaths().locateVenvPython3() },
        searxngUpgrader: SearxngUpgrader? = nil
    ) {
        self.processRunner = processRunner
        self.searxngPaths = searxngPaths
        self.mathStepsPaths = mathStepsPaths
        self.locateBrew = locateBrew
        self.locateNode = locateNode
        self.locateVenvPython3 = locateVenvPython3
        self.searxngUpgrader = searxngUpgrader ?? SearxngUpgrader(paths: searxngPaths, processRunner: processRunner)
    }

    // MARK: - Checking

    func checkForUpdates() async -> [RuntimeComponentUpdate] {
        var updates: [RuntimeComponentUpdate] = []

        // Node and Python come from Homebrew's list of outdated formulae.
        // (`UpdateChecker` has already run `brew update` just before this.)
        for formula in Self.runtimeFormulae(fromBrewOutdated: await outputLines(of: .brewOutdatedFormulae)) {
            let isNode = formula == "node"
            updates.append(RuntimeComponentUpdate(
                id: "brew.\(formula)",
                title: isNode ? "Node.js" : "Python (\(formula))",
                detail: "A newer \(formula) is available from Homebrew",
                upgrade: .brewUpgrade(formula: formula)
            ))
        }

        // SymPy in the app's own Python venv. mpmath is deliberately not checked on
        // its own: SymPy pins it (`mpmath<1.4`), so `pip install --upgrade
        // sympy` never moves it to the newest release, and offering it would
        // re-prompt on every launch. pip updates mpmath with SymPy as needed.
        let sympyChanges = Self.packageChanges(fromPipJSON: await output(of: .pipOutdatedForSympy))
            .filter { $0.name.lowercased() == "sympy" }
        if !sympyChanges.isEmpty {
            updates.append(RuntimeComponentUpdate(
                id: "pip.sympy", title: "SymPy",
                detail: sympyChanges.map(\.summary).joined(separator: ", "),
                upgrade: .pipUpgradeSympy
            ))
        }

        // mathsteps, the algebra-steps package.
        if let change = Self.npmChanges(fromNpmJSON: await output(of: .npmOutdatedMathsteps)).first {
            updates.append(RuntimeComponentUpdate(
                id: "npm.mathsteps", title: "Step-by-step algebra (mathsteps)",
                detail: change.summary, upgrade: .npmUpgradeMathsteps
            ))
        }

        // The private search engine. Its Python packages are pinned together by
        // SearXNG's own requirements, so they are never offered one by one: the
        // engine is upgraded to the newest upstream commit and pip brings along
        // the packages that commit requires.
        if let upgrade = await searxngUpgrader.availableUpgrade() {
            updates.append(RuntimeComponentUpdate(
                id: "searxng", title: "Search engine (SearXNG)",
                detail: "\(upgrade.installedCommit) → \(upgrade.latestCommit), with its packages",
                upgrade: .searxngUpgrade(commit: upgrade.latestCommit)
            ))
        }
        return updates
    }

    // MARK: - Running

    func run(_ command: RuntimeUpdateCommand) throws -> AsyncStream<ProcessOutputLine> {
        switch command {
        case .brewOutdatedFormulae:
            return processRunner.run(executableURL: try brew(), arguments: ["outdated", "--formula", "--quiet"])
        case .brewUpgrade(let formula):
            guard Self.isUpgradableFormula(formula) else { throw RuntimeUpdateCommandError.disallowedName(formula) }
            return processRunner.run(executableURL: try brew(), arguments: ["upgrade", formula])
        case .pipOutdatedInSearchVenv:
            guard FileManager.default.isExecutableFile(atPath: searxngPaths.venvPipURL.path) else {
                throw RuntimeUpdateCommandError.toolNotFound("search venv")
            }
            return processRunner.run(executableURL: searxngPaths.venvPipURL, arguments: ["list", "--outdated", "--format=json"])
        case .pipOutdatedForSympy:
            return processRunner.run(executableURL: try python(), arguments: ["-m", "pip", "list", "--outdated", "--format=json"])
        case .pipUpgradeSympy:
            return processRunner.run(executableURL: try python(), arguments: ["-m", "pip", "install", "--upgrade", "sympy"])
        case .npmOutdatedMathsteps:
            let node = try nodeURL()
            guard let npm = NodeCommandRunner.npmCLIScript(forNode: node) else { throw RuntimeUpdateCommandError.toolNotFound("npm") }
            return processRunner.run(executableURL: node, arguments: [npm.path, "outdated", "--prefix", mathStepsPaths.root.path, "--json"])
        case .searxngUpgrade(let commit):
            guard SearxngSourceDownloader.isValidCommit(commit) else { throw RuntimeUpdateCommandError.disallowedName(commit) }
            return searxngUpgrader.upgrade(to: commit)
        case .npmUpgradeMathsteps:
            let node = try nodeURL()
            guard let npm = NodeCommandRunner.npmCLIScript(forNode: node) else { throw RuntimeUpdateCommandError.toolNotFound("npm") }
            return processRunner.run(
                executableURL: node,
                arguments: [npm.path, "install", "--prefix", mathStepsPaths.root.path, "--no-audit", "--no-fund", "\(NodeCommandRunner.mathstepsPackageSpecifier)@latest"]
            )
        }
    }

    private func brew() throws -> URL {
        guard let url = locateBrew() else { throw RuntimeUpdateCommandError.toolNotFound("brew") }
        return url
    }

    private func python() throws -> URL {
        guard let url = locateVenvPython3() else { throw RuntimeUpdateCommandError.toolNotFound("python3") }
        return url
    }

    private func nodeURL() throws -> URL {
        guard let url = locateNode() else { throw RuntimeUpdateCommandError.toolNotFound("node") }
        return url
    }

    private func output(of command: RuntimeUpdateCommand) async -> String {
        (await outputLines(of: command)).joined(separator: "\n")
    }

    /// Standard output only; a failed or missing tool yields no lines.
    private func outputLines(of command: RuntimeUpdateCommand) async -> [String] {
        guard let stream = try? run(command) else { return [] }
        var lines: [String] = []
        for await line in stream where line.stream == .standardOutput { lines.append(line.text) }
        return lines
    }

    // MARK: - Parsing (pure, tested directly)

    /// `node` and `python@3.x` from `brew outdated --formula --quiet`.
    static func runtimeFormulae(fromBrewOutdated lines: [String]) -> [String] {
        lines
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter(isUpgradableFormula)
    }

    /// Only Node and versioned Python formulae are ever upgraded by the app.
    static func isUpgradableFormula(_ name: String) -> Bool {
        name == "node" || name.range(of: #"^python@3\.\d+$"#, options: .regularExpression) != nil
    }

    /// Package names go to `pip`/`npm` as argv; reject anything that could be a flag.
    static func isSafePackageName(_ name: String) -> Bool {
        name.range(of: #"^[A-Za-z0-9][A-Za-z0-9._-]*$"#, options: .regularExpression) != nil
    }

    struct VersionChange: Equatable, Sendable {
        let name: String
        let current: String
        let latest: String
        var summary: String { "\(name) \(current) → \(latest)" }
    }

    /// `[{"name": "x", "version": "1", "latest_version": "2"}]` from `pip list --outdated --format=json`.
    static func packageChanges(fromPipJSON json: String) -> [VersionChange] {
        struct Row: Decodable { let name: String; let version: String; let latest_version: String }
        guard let data = json.data(using: .utf8), let rows = try? JSONDecoder().decode([Row].self, from: data) else { return [] }
        return rows.filter { isSafePackageName($0.name) }.map { VersionChange(name: $0.name, current: $0.version, latest: $0.latest_version) }
    }

    /// `{"mathsteps": {"current": "0.2.0", "latest": "0.3.0"}}` from `npm outdated --json`.
    static func npmChanges(fromNpmJSON json: String) -> [VersionChange] {
        struct Row: Decodable { let current: String?; let latest: String? }
        guard let data = json.data(using: .utf8), let rows = try? JSONDecoder().decode([String: Row].self, from: data) else { return [] }
        return rows.compactMap { name, row in
            guard isSafePackageName(name), let latest = row.latest, latest != row.current else { return nil }
            return VersionChange(name: name, current: row.current ?? "not installed", latest: latest)
        }.sorted { $0.name < $1.name }
    }
}
