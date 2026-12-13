import Foundation

/// The fixed set of commands SakuraAgent is ever allowed to run. Free text
/// never reaches `Process` — every case here fully determines its arguments,
/// and `ollama pull` validates the model name against the manifest before use.
nonisolated enum AllowlistedCommand: Equatable, Sendable {
    case pullModel(name: String)
    /// A model the user typed in by hand (the "Other" field in the missing-
    /// model prompt). Not limited to the manifest, but the name must be a
    /// plain Ollama model reference — see `isValidUserChosenModelName`.
    case pullUserChosenModel(name: String)

    fileprivate var executableName: String { "ollama" }

    fileprivate var arguments: [String] {
        switch self {
        case .pullModel(let name), .pullUserChosenModel(let name):
            return ["pull", name]
        }
    }

    /// A human-readable label for the install checklist and console output.
    var displayDescription: String {
        switch self {
        case .pullModel(let name), .pullUserChosenModel(let name): return "Pull \(name)"
        }
    }
}

nonisolated enum AllowlistedCommandError: Error, Equatable {
    /// `pullModel` named a model that isn't in the manifest's required or
    /// optional lists — rejected before any process is launched.
    case modelNotInManifest(String)
    case executableNotFound(String)
    /// A hand-typed model name that isn't a plain Ollama model reference.
    case invalidModelName(String)
}

/// Runs only the fixed `AllowlistedCommand` cases, resolving `ollama`
/// to an absolute path and never invoking a shell. Model names passed to
/// `pullModel` are validated against `RequiredModelManifest` first, so no
/// free-form text from the model, a command, or user input is ever executed.
nonisolated struct AllowlistedCommandRunner {
    private let processRunner: any ProcessRunner
    private let manifest: RequiredModelManifest
    private let locateExecutable: @Sendable (String) -> URL?
    private let commandEnvironment: @Sendable () -> [String: String]?
    private let modelPuller: (any ModelPulling)?

    /// - Parameters:
    ///   - locateExecutable: finds the `ollama` program; by default the app's
    ///     own copy (or, for an external server, one already on the Mac).
    ///   - commandEnvironment: the environment commands run with, which must
    ///     point `ollama` at the active server; `nil` inherits the app's.
    ///   - modelPuller: downloads models through the server's API with real
    ///     progress; when `nil` the `ollama pull` program is run instead.
    init(
        processRunner: any ProcessRunner,
        manifest: RequiredModelManifest,
        locateExecutable: @escaping @Sendable (String) -> URL? = AllowlistedCommandRunner.defaultLocateOllama,
        commandEnvironment: @escaping @Sendable () -> [String: String]? = AllowlistedCommandRunner.defaultOllamaEnvironment,
        modelPuller: (any ModelPulling)? = nil
    ) {
        self.modelPuller = modelPuller
        self.processRunner = processRunner
        self.manifest = manifest
        self.locateExecutable = locateExecutable
        self.commandEnvironment = commandEnvironment
    }

    func run(_ command: AllowlistedCommand) throws -> AsyncStream<ProcessOutputLine> {
        if case .pullModel(let name) = command {
            let known = Set(manifest.requiredModelNames + manifest.optionalModelNames)
            guard known.contains(name) else {
                throw AllowlistedCommandError.modelNotInManifest(name)
            }
        }

        if case .pullUserChosenModel(let name) = command, !Self.isValidUserChosenModelName(name) {
            throw AllowlistedCommandError.invalidModelName(name)
        }

        // Downloads through the server's API: exact progress, no program to find.
        if let modelPuller {
            switch command {
            case .pullModel(let name), .pullUserChosenModel(let name):
                return modelPuller.pull(modelName: name)
            }
        }

        guard let executableURL = locateExecutable(command.executableName) else {
            throw AllowlistedCommandError.executableNotFound(command.executableName)
        }

        return processRunner.run(executableURL: executableURL, arguments: command.arguments, environment: commandEnvironment())
    }

    /// Letters, digits and `. _ - / :` only, starting with a letter or digit
    /// (so it can never read as a command-line option), at most 128
    /// characters. The name goes to `ollama pull` as one argv entry, never
    /// through a shell.
    static func isValidUserChosenModelName(_ name: String) -> Bool {
        guard (1...128).contains(name.count), let first = name.first, first.isLetter || first.isNumber else { return false }
        return name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "._-/:".contains($0)) }
    }

    /// The `ollama` program to run pulls with: the app's own downloaded copy
    /// when it manages the server, otherwise one already on the Mac, with the
    /// app's own copy as a last resort (it works as a client for any server).
    static func defaultLocateOllama(_ name: String) -> URL? {
        let ownCopy = EmbeddedOllamaPaths().installedBinaryURL
        if OllamaServerSettingsStore().mode == .builtIn { return ownCopy }
        let knownLocations = [
            "/opt/homebrew/bin/ollama",
            "/usr/local/bin/ollama",
            "/Applications/Ollama.app/Contents/Resources/ollama",
        ]
        for path in knownLocations where FileManager.default.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        return ownCopy
    }

    /// Points `ollama pull` at the active server (the CLI reads `OLLAMA_HOST`).
    static func defaultOllamaEnvironment() -> [String: String]? {
        let baseURL = OllamaServerSettingsStore().baseURL
        guard let host = baseURL.host else { return nil }
        var environment = ProcessInfo.processInfo.environment
        environment["OLLAMA_HOST"] = baseURL.port.map { "\(host):\($0)" } ?? host
        return environment
    }

    /// Checks the two standard Homebrew install locations (Apple Silicon and Intel).
    /// Still used to find Homebrew for the optional Node and Python offers.
    static func defaultLocateExecutable(_ name: String) -> URL? {
        let candidates = [
            "/opt/homebrew/bin/\(name)",
            "/usr/local/bin/\(name)",
        ]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        return nil
    }
}
