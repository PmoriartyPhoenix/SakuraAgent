import Foundation

/// The fixed set of commands SakuraAgent is ever allowed to run. Free text
/// never reaches `Process` — every case here fully determines its arguments,
/// and `ollama pull` validates the model name against the manifest before use.
nonisolated enum AllowlistedCommand: Equatable, Sendable {
    case installOllama
    case upgradeOllama
    case startOllamaService
    case pullModel(name: String)
    /// A model the user typed in by hand (the "Other" field in the missing-
    /// model prompt). Not limited to the manifest, but the name must be a
    /// plain Ollama model reference — see `isValidUserChosenModelName`.
    case pullUserChosenModel(name: String)
    /// Refreshes Homebrew's own formula/tap metadata (`brew update`). This is
    /// what makes Homebrew itself, and its record of Ollama's dependency
    /// versions, current — it must run before `checkOllamaOutdated` can give
    /// a meaningful answer.
    case refreshHomebrewMetadata
    /// Asks Homebrew whether a newer Ollama formula (and therefore its pinned
    /// dependencies) is available, without installing it.
    case checkOllamaOutdated

    fileprivate var executableName: String {
        switch self {
        case .installOllama, .upgradeOllama, .startOllamaService, .refreshHomebrewMetadata, .checkOllamaOutdated:
            return "brew"
        case .pullModel, .pullUserChosenModel:
            return "ollama"
        }
    }

    fileprivate var arguments: [String] {
        switch self {
        case .installOllama:
            return ["install", "ollama"]
        case .upgradeOllama:
            return ["upgrade", "ollama"]
        case .startOllamaService:
            return ["services", "start", "ollama"]
        case .pullModel(let name), .pullUserChosenModel(let name):
            return ["pull", name]
        case .refreshHomebrewMetadata:
            return ["update"]
        case .checkOllamaOutdated:
            return ["outdated", "ollama"]
        }
    }

    /// A human-readable label for the install checklist and console output.
    var displayDescription: String {
        switch self {
        case .installOllama: return "Install Ollama"
        case .upgradeOllama: return "Upgrade Ollama"
        case .startOllamaService: return "Start Ollama service"
        case .pullModel(let name), .pullUserChosenModel(let name): return "Pull \(name)"
        case .refreshHomebrewMetadata: return "Refresh Homebrew"
        case .checkOllamaOutdated: return "Check Ollama for updates"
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

/// Runs only the fixed `AllowlistedCommand` cases, resolving `brew`/`ollama`
/// to an absolute path and never invoking a shell. Model names passed to
/// `pullModel` are validated against `RequiredModelManifest` first, so no
/// free-form text from the model, a command, or user input is ever executed.
nonisolated struct AllowlistedCommandRunner {
    private let processRunner: any ProcessRunner
    private let manifest: RequiredModelManifest
    private let locateExecutable: @Sendable (String) -> URL?

    init(
        processRunner: any ProcessRunner,
        manifest: RequiredModelManifest,
        locateExecutable: @escaping @Sendable (String) -> URL? = AllowlistedCommandRunner.defaultLocateExecutable
    ) {
        self.processRunner = processRunner
        self.manifest = manifest
        self.locateExecutable = locateExecutable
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

        guard let executableURL = locateExecutable(command.executableName) else {
            throw AllowlistedCommandError.executableNotFound(command.executableName)
        }

        return processRunner.run(executableURL: executableURL, arguments: command.arguments)
    }

    /// Letters, digits and `. _ - / :` only, starting with a letter or digit
    /// (so it can never read as a command-line option), at most 128
    /// characters. The name goes to `ollama pull` as one argv entry, never
    /// through a shell.
    static func isValidUserChosenModelName(_ name: String) -> Bool {
        guard (1...128).contains(name.count), let first = name.first, first.isLetter || first.isNumber else { return false }
        return name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "._-/:".contains($0)) }
    }

    /// Checks the two standard Homebrew install locations (Apple Silicon and Intel).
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
