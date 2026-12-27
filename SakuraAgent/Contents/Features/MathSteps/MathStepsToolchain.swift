import Foundation

/// Every on-disk location the step-by-step algebra tool uses — all under
/// Application Support, like `SearxngPaths`. The npm packages live here
/// (npm's equivalent of a Python venv: a private install directory) and
/// nothing is installed globally.
nonisolated struct MathStepsPaths: Sendable {
    let root: URL

    init(root: URL = MathStepsPaths.defaultRoot) {
        self.root = root
    }

    static var defaultRoot: URL {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("SakuraAgent/MathSteps", isDirectory: true)
    }

    /// Where `npm install --prefix` puts the packages.
    var nodeModulesDirectory: URL { root.appendingPathComponent("node_modules", isDirectory: true) }
    var mathstepsPackageDirectory: URL { nodeModulesDirectory.appendingPathComponent("mathsteps", isDirectory: true) }
}

/// The fixed set of Node operations the app is ever allowed to run. Same
/// allowlist philosophy as `PythonEnvironmentCommand`: no shell, only
/// absolute executable paths, and the only dynamic input (`solveSteps`) is
/// passed as plain argv data to a bundled script, never as code.
nonisolated enum NodeCommand: Equatable, Sendable {
    /// Prints `ok` when Node is at least `NodeCommandRunner.minimumMajorVersion`.
    case checkNodeVersion
    /// `brew install node` (the current release — Node 26 at the time of writing).
    case installHomebrewNode
    /// `npm install --prefix <MathSteps dir> mathsteps`, into the app's own directory.
    case installMathsteps
    case checkMathstepsImportable
    /// `kind` is `"arithmetic"`, `"expression"` or `"equation"`.
    case solveSteps(kind: String, expression: String)
}

nonisolated enum NodeCommandError: Error, Equatable {
    case nodeNotFound
    case homebrewNotFound
    case npmNotFound
    case stepsScriptNotFound
}

/// Runs `NodeCommand`s against the user's Node (found at the standard
/// Homebrew locations) and the app's private package directory.
nonisolated struct NodeCommandRunner: Sendable {
    /// Oldest Node the tool accepts; Homebrew installs the current release,
    /// which is far newer.
    static let minimumMajorVersion = 18
    /// Pinned once a first install has been verified; unpinned until then.
    static let mathstepsPackageSpecifier = "mathsteps"

    /// The bundled script that wraps mathsteps — the only JavaScript ever run.
    static let stepsScriptPath: String = Bundle.main.path(forResource: "math_steps", ofType: "js") ?? ""

    private let processRunner: any ProcessRunner
    private let paths: MathStepsPaths
    private let locateNode: @Sendable () -> URL?
    private let locateBrew: @Sendable () -> URL?
    private let stepsScriptPath: String

    init(
        processRunner: any ProcessRunner,
        paths: MathStepsPaths = MathStepsPaths(),
        locateNode: @escaping @Sendable () -> URL? = NodeCommandRunner.defaultLocateNode,
        locateBrew: @escaping @Sendable () -> URL? = { AllowlistedCommandRunner.defaultLocateExecutable("brew") },
        stepsScriptPath: String = NodeCommandRunner.stepsScriptPath
    ) {
        self.processRunner = processRunner
        self.paths = paths
        self.locateNode = locateNode
        self.locateBrew = locateBrew
        self.stepsScriptPath = stepsScriptPath
    }

    /// Whether Homebrew is present, so the UI can offer the one-click install.
    var isHomebrewAvailable: Bool { locateBrew() != nil }
    var isNodeFound: Bool { locateNode() != nil }

    func run(_ command: NodeCommand) throws -> AsyncStream<ProcessOutputLine> {
        switch command {
        case .installHomebrewNode:
            guard let brew = locateBrew() else { throw NodeCommandError.homebrewNotFound }
            return processRunner.run(executableURL: brew, arguments: ["install", "node"])
        case .checkNodeVersion:
            let node = try requireNode()
            return processRunner.run(
                executableURL: node,
                arguments: ["-e", "console.log(parseInt(process.versions.node) >= \(Self.minimumMajorVersion) ? 'ok' : 'too_old')"]
            )
        case .installMathsteps:
            let node = try requireNode()
            guard let npmCLI = Self.npmCLIScript(forNode: node) else { throw NodeCommandError.npmNotFound }
            try? FileManager.default.createDirectory(at: paths.root, withIntermediateDirectories: true)
            // npm runs through `node npm-cli.js`: a GUI app's PATH has no `node`,
            // which npm's own `#!/usr/bin/env node` launcher would need.
            return processRunner.run(
                executableURL: node,
                arguments: [npmCLI.path, "install", "--prefix", paths.root.path, "--no-audit", "--no-fund", Self.mathstepsPackageSpecifier]
            )
        case .checkMathstepsImportable:
            let node = try requireNode()
            return processRunner.run(
                executableURL: node,
                arguments: ["-e", "require(process.argv[1]); console.log('ok')", paths.mathstepsPackageDirectory.path]
            )
        case .solveSteps(let kind, let expression):
            let node = try requireNode()
            guard !stepsScriptPath.isEmpty else { throw NodeCommandError.stepsScriptNotFound }
            return processRunner.run(
                executableURL: node,
                arguments: [stepsScriptPath, paths.nodeModulesDirectory.path, kind, expression]
            )
        }
    }

    private func requireNode() throws -> URL {
        guard let node = locateNode() else { throw NodeCommandError.nodeNotFound }
        return node
    }

    /// The Homebrew prefixes, in the order they're checked, unless a source was chosen
    /// (`RuntimeLocator` then uses the app's own copy or the location the person picked).
    static let systemNodeCandidates = ["/opt/homebrew/bin/node", "/usr/local/bin/node"]

    static func defaultLocateNode() -> URL? {
        RuntimeLocator().locate(.node, systemCandidates: systemNodeCandidates)
    }

    /// npm's entry script sits at `<prefix>/lib/node_modules/npm/bin/npm-cli.js`,
    /// next to the `bin/node` it ships with (checked both through and not
    /// through the Homebrew symlink).
    static func npmCLIScript(forNode node: URL) -> URL? {
        for candidate in [node, node.resolvingSymlinksInPath()] {
            let prefix = candidate.deletingLastPathComponent().deletingLastPathComponent()
            let script = prefix.appendingPathComponent("lib/node_modules/npm/bin/npm-cli.js")
            if FileManager.default.fileExists(atPath: script.path) { return script }
        }
        return nil
    }
}

/// Where the step-by-step algebra tool stands, in the order problems are fixed.
nonisolated enum MathStepsAvailability: Equatable, Sendable {
    case ready
    case nodeMissing
    case nodeTooOld
    case packageNotInstalled
}

/// Reads Node's and mathsteps' state without ever installing anything.
nonisolated struct MathStepsAvailabilityChecker: Sendable {
    private let commandRunner: NodeCommandRunner

    init(commandRunner: NodeCommandRunner = NodeCommandRunner(processRunner: FoundationProcessRunner())) {
        self.commandRunner = commandRunner
    }

    func availability() async -> MathStepsAvailability {
        guard commandRunner.isNodeFound else { return .nodeMissing }
        guard await printsOK(.checkNodeVersion) else { return .nodeTooOld }
        guard await printsOK(.checkMathstepsImportable) else { return .packageNotInstalled }
        return .ready
    }

    /// `ProcessRunner` can't report exit codes, so success is `ok` on stdout.
    private func printsOK(_ command: NodeCommand) async -> Bool {
        guard let stream = try? commandRunner.run(command) else { return false }
        for await line in stream where line.stream == .standardOutput && line.text.contains("ok") {
            return true
        }
        return false
    }
}

/// Produces the intermediate steps (distribute, FOIL, collect like terms…)
/// for a math problem; `nil` when the tool isn't available or can't do it.
nonisolated protocol MathStepsProviding: Sendable {
    func steps(kind: String, expression: String) async -> [String]?
}

private nonisolated struct MathStepsReplyStep: Decodable {
    let rule: String
    let from: String
    let to: String
    let substeps: [MathStepsReplyStep]?
}

private nonisolated struct MathStepsReply: Decodable {
    let ok: Bool
    let steps: [MathStepsReplyStep]?
}

/// Runs `math_steps.js` (mathsteps) under Node and formats its steps as
/// numbered, human-readable lines. A wall-clock timeout stops a runaway
/// script, the same cooperative-cancellation pattern as `PythonMathSolver`.
nonisolated struct NodeMathStepsSolver: MathStepsProviding {
    private let commandRunner: NodeCommandRunner
    private let timeout: Duration

    init(
        commandRunner: NodeCommandRunner = NodeCommandRunner(processRunner: FoundationProcessRunner()),
        timeout: Duration = .seconds(8)
    ) {
        self.commandRunner = commandRunner
        self.timeout = timeout
    }

    func steps(kind: String, expression: String) async -> [String]? {
        let collectingTask = Task { () -> [String]? in
            var standardOutput = ""
            do {
                for await line in try commandRunner.run(.solveSteps(kind: kind, expression: expression)) {
                    try Task.checkCancellation()
                    if line.stream == .standardOutput { standardOutput += line.text }
                }
            } catch {
                return nil
            }
            return Self.format(standardOutput)
        }
        let timeoutTask = Task {
            try? await Task.sleep(for: timeout)
            collectingTask.cancel()
        }
        let result = await collectingTask.value
        timeoutTask.cancel()
        return result
    }

    /// `nil` unless the script reported at least one step.
    static func format(_ standardOutput: String) -> [String]? {
        guard
            let data = standardOutput.data(using: .utf8),
            let reply = try? JSONDecoder().decode(MathStepsReply.self, from: data),
            reply.ok, let steps = reply.steps, !steps.isEmpty
        else { return nil }
        var lines: [String] = []
        for (index, step) in steps.enumerated() {
            lines.append("\(index + 1). \(step.rule): \(step.from)  →  \(step.to)")
            for substep in step.substeps ?? [] {
                lines.append("    • \(substep.rule): \(substep.from)  →  \(substep.to)")
            }
        }
        return lines
    }
}
