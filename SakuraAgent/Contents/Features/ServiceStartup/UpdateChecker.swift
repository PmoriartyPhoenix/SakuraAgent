import Foundation

/// What "check for updates" found.
nonisolated struct UpdateCheckResult: Equatable, Sendable {
    /// True if a newer Ollama server release than the installed one exists.
    let ollamaUpdateAvailable: Bool
    /// Every model in the manifest (required and optional) — the fallback
    /// list when installed models couldn't be compared with the registry.
    /// `ollama pull` only downloads layers that actually changed, so
    /// re-pulling the whole list is safe, just slower.
    let modelNamesToRecheck: [String]
    /// Set only when model versions were actually compared with the registry:
    /// exactly the installed models that have a newer version. `nil` when no
    /// version check ran, in which case `modelNamesToRecheck` is the
    /// everything-might-have-changed fallback.
    var outdatedModelNames: [String]? = nil
}

/// Checks the Ollama server and the models for updates. Never updates
/// anything itself — every result is surfaced to the user as a prompt before
/// anything is downloaded.
nonisolated struct UpdateChecker {
    private let commandRunner: AllowlistedCommandRunner
    private let manifest: RequiredModelManifest
    private let isOllamaUpdateAvailable: @Sendable () async -> Bool
    private let modelVersionChecker: ModelVersionChecker?

    /// - Parameter isOllamaUpdateAvailable: asks the active Ollama runtime
    ///   whether a newer server release exists (always `false` for an
    ///   external server, which the app doesn't update).
    init(
        commandRunner: AllowlistedCommandRunner,
        manifest: RequiredModelManifest,
        isOllamaUpdateAvailable: @escaping @Sendable () async -> Bool = { false },
        modelVersionChecker: ModelVersionChecker? = nil
    ) {
        self.commandRunner = commandRunner
        self.manifest = manifest
        self.isOllamaUpdateAvailable = isOllamaUpdateAvailable
        self.modelVersionChecker = modelVersionChecker
    }

    func checkForUpdates() async throws -> UpdateCheckResult {
        let ollamaUpdateAvailable = await isOllamaUpdateAvailable()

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
