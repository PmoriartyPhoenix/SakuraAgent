import Foundation

/// What "check for updates" found.
nonisolated struct UpdateCheckResult: Equatable, Sendable {
    /// True if Homebrew reports a newer Ollama formula available. Because a
    /// formula bump also carries its pinned dependency versions, this one
    /// check covers both "is Ollama itself outdated" and "are Ollama's
    /// Homebrew dependencies outdated".
    let ollamaUpdateAvailable: Bool
    /// Every model in the manifest (required and optional) — the candidate
    /// list for "check for model updates". Ollama has no cheap per-model
    /// version/digest comparison (flagged as a still-open question in the
    /// plan), so the only way to know if a model or one of the layers it
    /// depends on changed is to re-run `ollama pull`, which only downloads
    /// layers that actually changed.
    let modelNamesToRecheck: [String]
    /// Set only when model versions were actually compared with the registry:
    /// exactly the installed models that have a newer version. `nil` when no
    /// version check ran, in which case `modelNamesToRecheck` is the
    /// everything-might-have-changed fallback.
    var outdatedModelNames: [String]? = nil
}

nonisolated enum UpdateCheckerError: Error, Equatable {
    case homebrewNotInstalled
}

/// Checks Ollama (and, via its Homebrew formula, its pinned dependencies) for
/// updates, and lists the models whose layers should be re-pulled to pick up
/// any upstream changes. Never updates anything itself — every result here is
/// surfaced to the user as a prompt before `HomebrewServiceLauncher` or
/// `AllowlistedCommandRunner.run(.pullModel)` actually runs anything.
nonisolated struct UpdateChecker {
    private let commandRunner: AllowlistedCommandRunner
    private let manifest: RequiredModelManifest
    private let isHomebrewInstalled: @Sendable () -> Bool
    private let modelVersionChecker: ModelVersionChecker?

    init(
        commandRunner: AllowlistedCommandRunner,
        manifest: RequiredModelManifest,
        isHomebrewInstalled: @escaping @Sendable () -> Bool = HomebrewServiceLauncher.defaultIsHomebrewInstalled,
        modelVersionChecker: ModelVersionChecker? = nil
    ) {
        self.commandRunner = commandRunner
        self.manifest = manifest
        self.isHomebrewInstalled = isHomebrewInstalled
        self.modelVersionChecker = modelVersionChecker
    }

    /// Runs `brew update` (refreshes Homebrew's own metadata and every
    /// formula's recorded dependency versions) then `brew outdated ollama`.
    func checkForUpdates() async throws -> UpdateCheckResult {
        guard isHomebrewInstalled() else { throw UpdateCheckerError.homebrewNotInstalled }

        for await _ in try commandRunner.run(.refreshHomebrewMetadata) {}

        var outdatedOutputLines: [String] = []
        for await line in try commandRunner.run(.checkOllamaOutdated) {
            outdatedOutputLines.append(line.text)
        }
        let ollamaUpdateAvailable = outdatedOutputLines.contains { $0.localizedCaseInsensitiveContains("ollama") }

        let allModelNames = manifest.requiredModelNames + manifest.optionalModelNames
        // With a version checker, only models whose registry digest differs
        // are offered; without one, everything is (the old behavior).
        let outdatedModelNames = await modelVersionChecker?.outdatedModelNames(among: allModelNames)
        return UpdateCheckResult(
            ollamaUpdateAvailable: ollamaUpdateAvailable,
            modelNamesToRecheck: outdatedModelNames ?? allModelNames,
            outdatedModelNames: outdatedModelNames
        )
    }
}
