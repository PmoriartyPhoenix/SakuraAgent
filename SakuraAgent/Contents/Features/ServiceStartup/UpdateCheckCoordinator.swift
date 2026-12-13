import Foundation
import Observation

/// Drives the Settings "Check for Ollama and model updates" action (plan,
/// Phase 8): runs Phase 1's `UpdateChecker`, then — if the user confirms —
/// runs the upgrade and any model re-pulls through the same allowlisted
/// command machinery `StartupCoordinator` uses, reusing `InstallStepChecklist`
/// so the result renders through the same checklist UI piece.
enum UpdateCheckPhase: Equatable {
    case idle
    case checking
    case upToDate
    case updatesAvailable(ollamaUpdateAvailable: Bool, modelNamesToRecheck: [String])
    case applyingUpdates
    case cancelled
    case failed(message: String)
}

@MainActor
@Observable
final class UpdateCheckCoordinator {
    private(set) var phase: UpdateCheckPhase = .idle
    let checklist = InstallStepChecklist(steps: [])
    private(set) var consoleLines: [String] = []
    /// Real download progress (0...1) of the checklist rows downloading now.
    private(set) var stepProgress: [String: Double] = [:]

    func runningProgress(forStep stepID: String) -> Double? { stepProgress[stepID] }

    /// Node, Python, SymPy, mathsteps and the search packages with a newer
    /// version, found by the last `checkForUpdates()`.
    private(set) var runtimeUpdates: [RuntimeComponentUpdate] = []

    private let updateChecker: UpdateChecker
    private let commandRunner: AllowlistedCommandRunner
    private let runtimeUpdater: (any RuntimeDependencyUpdating)?
    private let ollamaRuntime: any OllamaRuntimeManaging
    /// Restarts the private search engine after it was upgraded, so it runs the new version.
    private let restartSearchEngine: (@MainActor () async -> Void)?
    let manifest: RequiredModelManifest
    private var runningTask: Task<Void, Never>?

    init(
        updateChecker: UpdateChecker,
        commandRunner: AllowlistedCommandRunner,
        ollamaRuntime: any OllamaRuntimeManaging,
        manifest: RequiredModelManifest = RequiredModelManifest(models: []),
        runtimeUpdater: (any RuntimeDependencyUpdating)? = nil,
        restartSearchEngine: (@MainActor () async -> Void)? = nil
    ) {
        self.restartSearchEngine = restartSearchEngine
        self.ollamaRuntime = ollamaRuntime
        self.updateChecker = updateChecker
        self.commandRunner = commandRunner
        self.manifest = manifest
        self.runtimeUpdater = runtimeUpdater
    }

    func checkForUpdates() async {
        phase = .checking
        do {
            let result = try await updateChecker.checkForUpdates()
            runtimeUpdates = await runtimeUpdater?.checkForUpdates() ?? []
            if result.ollamaUpdateAvailable || !result.modelNamesToRecheck.isEmpty || !runtimeUpdates.isEmpty {
                phase = .updatesAvailable(ollamaUpdateAvailable: result.ollamaUpdateAvailable, modelNamesToRecheck: result.modelNamesToRecheck)
            } else {
                phase = .upToDate
            }
        } catch {
            phase = .failed(message: appString("Couldn't check for updates: \(String(describing: error))"))
        }
    }

    /// Acknowledges a failed update or install and returns to the starting
    /// state, so the user can move on without re-running the check.
    func dismissFailure() {
        guard case .failed = phase else { return }
        phase = .idle
    }

    func cancelCurrentAction() {
        runningTask?.cancel()
    }

    /// Runs the Ollama upgrade (if available) then re-pulls `modelNames` in
    /// order, streaming output into `consoleLines` and `checklist` exactly
    /// like `StartupCoordinator`'s install flow.
    func applyUpdates(modelNames: [String]) {
        guard case .updatesAvailable(let ollamaUpdateAvailable, _) = phase else { return }
        runningTask = Task { [weak self] in
            await self?.performApplyUpdates(ollamaUpdateAvailable: ollamaUpdateAvailable, modelNames: modelNames)
        }
    }

    private func performApplyUpdates(ollamaUpdateAvailable: Bool, modelNames: [String]) async {
        phase = .applyingUpdates
        consoleLines = []

        if ollamaUpdateAvailable {
            guard await runStep(id: "upgradeOllama", title: appString("Upgrade Ollama"), operation: { [ollamaRuntime] report in
                try await ollamaRuntime.updateToLatest(report: report)
            }) else { return }
        }
        // Runtime dependencies (Node, Python, SymPy, mathsteps) the user was shown.
        if let runtimeUpdater {
            for update in runtimeUpdates {
                guard let command = update.upgrade else { continue }
                guard await runStep(id: update.id, title: appString("Upgrade \(update.title)"), stream: { try runtimeUpdater.run(command) }) else { return }
                if case .searxngUpgrade = command { await restartSearchEngine?() }
            }
            runtimeUpdates = []
        }
        for modelName in modelNames {
            guard await runStep(id: "pull.\(modelName)", title: appString("Pull \(modelName)"), command: .pullModel(name: modelName)) else { return }
        }
        phase = .upToDate
    }

    /// Installs one optional model on demand (Settings' "install a model"
    /// action) — reuses the same allowlisted-pull plus checklist/console
    /// machinery as `applyUpdates`. The model name is validated against
    /// `manifest` by `AllowlistedCommandRunner` itself before anything
    /// runs, same as every other pull in this app.
    func installOptionalModel(_ modelName: String) {
        guard phase == .idle || phase == .upToDate else { return }
        runningTask = Task { [weak self] in
            await self?.performInstallOptionalModel(modelName)
        }
    }

    private func performInstallOptionalModel(_ modelName: String) async {
        phase = .applyingUpdates
        consoleLines = []
        guard await runStep(id: "install.\(modelName)", title: appString("Install \(modelName)"), command: .pullModel(name: modelName)) else { return }
        phase = .upToDate
    }

    /// Returns `true` if the step succeeded and the caller should continue;
    /// `false` if it was cancelled or failed, having already set `phase`.
    private func runStep(id: String, title: String, command: AllowlistedCommand) async -> Bool {
        await runStep(id: id, title: title, stream: { [commandRunner] in try commandRunner.run(command) })
    }

    /// A step that is an async operation (such as installing the Ollama
    /// server) rather than a command; it reports progress lines as it goes.
    private func runStep(id: String, title: String, operation: (@escaping @Sendable (OllamaInstallEvent) -> Void) async throws -> Void) async -> Bool {
        checklist.appendStep(id: id, title: title)
        checklist.start(id)
        do {
            defer { stepProgress[id] = nil }
            try await operation { [weak self] event in
                Task { @MainActor [weak self] in
                    switch event {
                    case .message(let line): self?.consoleLines.append(line)
                    case .progress(let fraction): self?.stepProgress[id] = fraction
                    }
                }
            }
            try Task.checkCancellation()
            checklist.succeed(id)
            return true
        } catch is CancellationError {
            checklist.cancel(id)
            phase = .cancelled
            return false
        } catch {
            checklist.fail(id, message: error.localizedDescription)
            phase = .failed(message: appString("\(title) failed: \(error.localizedDescription)"))
            return false
        }
    }

    private func runStep(id: String, title: String, stream: () throws -> AsyncStream<ProcessOutputLine>) async -> Bool {
        checklist.appendStep(id: id, title: title)
        checklist.start(id)
        defer { stepProgress[id] = nil }
        do {
            for await line in try stream() {
                try Task.checkCancellation()
                consoleLines.append(line.text)
                if let fraction = line.fraction { stepProgress[id] = fraction }
            }
            try Task.checkCancellation()
            checklist.succeed(id)
            return true
        } catch is CancellationError {
            checklist.cancel(id)
            phase = .cancelled
            return false
        } catch {
            checklist.fail(id, message: "\(error)")
            phase = .failed(message: appString("\(title) failed: \(String(describing: error))"))
            return false
        }
    }
}
