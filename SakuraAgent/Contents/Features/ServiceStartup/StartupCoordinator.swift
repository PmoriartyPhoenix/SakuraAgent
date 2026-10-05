import Foundation
import Observation

/// Where the startup flow currently stands. Drives which prompt/button the
/// splash screen shows.
enum StartupPhase: Equatable {
    case checking
    case homebrewMissing
    case promptInstallOllama
    case declinedInstallOllama
    case installingOllama
    case promptStartOllama
    case declinedStartOllama
    case startingOllama
    case promptPullMissingModels([String])
    case pullingModels
    case ready
    case cancelled
    case failed(message: String)
}

private enum StartupStepID {
    static let checkHomebrew = "checkHomebrew"
    static let checkOllamaInstalled = "checkOllamaInstalled"
    static let checkOllamaRunning = "checkOllamaRunning"
    static let checkRequiredModels = "checkRequiredModels"
    static func pullModel(_ name: String) -> String { "pullModel.\(name)" }
}

/// Drives the Phase 1 startup flow end to end: Homebrew present, Ollama
/// installed, Ollama running, required models present — prompting before any
/// fix-it action and polling after starting the service, per the plan's
/// "Startup flow" and "Error states" sections. `SplashScreenView` and
/// `InstallProgressConsoleView` render `phase`, `checklist`, and
/// `consoleLines`; neither talks to `ProcessRunner` or
/// `OllamaServiceHealthChecker` directly.
@MainActor
@Observable
final class StartupCoordinator {
    private(set) var phase: StartupPhase = .checking
    let checklist: InstallStepChecklist
    /// Live output from whatever allowlisted command is currently running,
    /// for the install console pane. Cleared at the start of each action.
    private(set) var consoleLines: [String] = []
    /// Optional models not currently installed, offered once `phase` reaches
    /// `.ready` (plan: "optional models are offered but never block
    /// startup"). Pulling one (`userConfirmedPullOptionalModel`) doesn't
    /// change `phase` away from `.ready`.
    private(set) var optionalModelNamesAvailable: [String] = []
    /// Set while an optional-model pull is running, keyed by model name, so
    /// the UI can show per-model progress without a phase change.
    private(set) var optionalModelPullInProgress: String?

    private let healthChecker: OllamaServiceHealthChecker
    private let homebrewLauncher: HomebrewServiceLauncher
    private let commandRunner: AllowlistedCommandRunner
    private let manifest: RequiredModelManifest
    private let isHomebrewInstalled: @Sendable () -> Bool
    private let isOllamaInstalled: @Sendable () -> Bool
    private let hasSufficientDiskSpace: @Sendable () -> Bool
    private let pollInterval: Duration
    private let maxPollAttempts: Int

    /// The in-flight install/start/pull action, if any. Cancelling it causes
    /// the consuming `for await` loop to stop, which tears down the
    /// `AsyncStream` and (via `FoundationProcessRunner`'s `onTermination`)
    /// politely terminates the underlying process — the plan's Cancel button.
    private var runningTask: Task<Void, Never>?

    init(
        healthChecker: OllamaServiceHealthChecker,
        homebrewLauncher: HomebrewServiceLauncher,
        commandRunner: AllowlistedCommandRunner,
        manifest: RequiredModelManifest,
        isHomebrewInstalled: @escaping @Sendable () -> Bool = HomebrewServiceLauncher.defaultIsHomebrewInstalled,
        isOllamaInstalled: @escaping @Sendable () -> Bool = { AllowlistedCommandRunner.defaultLocateExecutable("ollama") != nil },
        hasSufficientDiskSpace: @escaping @Sendable () -> Bool = { DiskSpaceChecker.hasSufficientSpaceForModelPull() },
        pollInterval: Duration = .seconds(1),
        maxPollAttempts: Int = 15
    ) {
        self.healthChecker = healthChecker
        self.homebrewLauncher = homebrewLauncher
        self.commandRunner = commandRunner
        self.manifest = manifest
        self.isHomebrewInstalled = isHomebrewInstalled
        self.isOllamaInstalled = isOllamaInstalled
        self.hasSufficientDiskSpace = hasSufficientDiskSpace
        self.pollInterval = pollInterval
        self.maxPollAttempts = maxPollAttempts

        self.checklist = InstallStepChecklist(steps: [
            InstallStep(id: StartupStepID.checkHomebrew, title: "Check Homebrew"),
            InstallStep(id: StartupStepID.checkOllamaInstalled, title: "Check Ollama is installed"),
            InstallStep(id: StartupStepID.checkOllamaRunning, title: "Check Ollama is running"),
            InstallStep(id: StartupStepID.checkRequiredModels, title: "Check required models"),
        ])
    }

    /// Runs the read-only checks (no install/start actions) and sets `phase`
    /// to whatever the user needs to confirm next, or `.ready`.
    func start() async {
        phase = .checking

        checklist.start(StartupStepID.checkHomebrew)
        guard isHomebrewInstalled() else {
            checklist.fail(StartupStepID.checkHomebrew, message: "Homebrew was not found")
            phase = .homebrewMissing
            return
        }
        checklist.succeed(StartupStepID.checkHomebrew)

        checklist.start(StartupStepID.checkOllamaInstalled)
        guard isOllamaInstalled() else {
            checklist.fail(StartupStepID.checkOllamaInstalled, message: "Ollama is not installed")
            phase = .promptInstallOllama
            return
        }
        checklist.succeed(StartupStepID.checkOllamaInstalled)

        await checkOllamaRunningThenModels()
    }

    /// Stops whatever install/start/pull action is in flight. The checklist
    /// step it was running is left in a "cancelled" state with a Retry path
    /// via `retry()`.
    func cancelCurrentAction() {
        runningTask?.cancel()
    }

    func userConfirmedInstallOllama() {
        runningTask = Task { [weak self] in await self?.performInstallOllama() }
    }

    /// The plan's "user declines" error state: stops at a readable message
    /// with a Retry path, rather than silently doing nothing.
    func userDeclinedInstallOllama() {
        phase = .declinedInstallOllama
    }

    func userConfirmedStartOllama() {
        runningTask = Task { [weak self] in await self?.performStartOllama() }
    }

    func userDeclinedStartOllama() {
        phase = .declinedStartOllama
    }

    func userConfirmedPullMissingModels() {
        runningTask = Task { [weak self] in await self?.performPullMissingModels() }
    }

    /// Pulls one optional model without leaving `.ready` or blocking startup.
    func userConfirmedPullOptionalModel(_ modelName: String) {
        guard phase == .ready, optionalModelPullInProgress == nil else { return }
        runningTask = Task { [weak self] in await self?.performPullOptionalModel(modelName) }
    }

    /// Resets the checklist and console, then runs the read-only checks again.
    func retry() async {
        checklist.reset()
        consoleLines = []
        await start()
    }

    private func performInstallOllama() async {
        phase = .installingOllama
        consoleLines = []
        checklist.start(StartupStepID.checkOllamaInstalled)
        do {
            for await line in try homebrewLauncher.installOllama() {
                try Task.checkCancellation()
                consoleLines.append(line.text)
            }
            try Task.checkCancellation()
        } catch is CancellationError {
            checklist.cancel(StartupStepID.checkOllamaInstalled)
            phase = .cancelled
            return
        } catch {
            checklist.fail(StartupStepID.checkOllamaInstalled, message: "\(error)")
            phase = .failed(message: "Couldn't install Ollama: \(error)")
            return
        }
        guard isOllamaInstalled() else {
            checklist.fail(StartupStepID.checkOllamaInstalled, message: "Install finished but Ollama still isn't found")
            phase = .failed(message: "Install finished but Ollama still isn't found")
            return
        }
        checklist.succeed(StartupStepID.checkOllamaInstalled)
        await checkOllamaRunningThenModels()
    }

    private func performStartOllama() async {
        phase = .startingOllama
        consoleLines = []
        checklist.start(StartupStepID.checkOllamaRunning)
        do {
            for await line in try homebrewLauncher.startOllamaService() {
                try Task.checkCancellation()
                consoleLines.append(line.text)
            }
            try Task.checkCancellation()
        } catch is CancellationError {
            checklist.cancel(StartupStepID.checkOllamaRunning)
            phase = .cancelled
            return
        } catch {
            checklist.fail(StartupStepID.checkOllamaRunning, message: "\(error)")
            phase = .failed(message: "Couldn't start Ollama: \(error)")
            return
        }

        for attempt in 0..<maxPollAttempts {
            if Task.isCancelled {
                checklist.cancel(StartupStepID.checkOllamaRunning)
                phase = .cancelled
                return
            }
            if case .reachable(let installedModelNames) = await healthChecker.checkHealth() {
                checklist.succeed(StartupStepID.checkOllamaRunning)
                await checkRequiredModels(installedModelNames: installedModelNames)
                return
            }
            if attempt < maxPollAttempts - 1 {
                try? await Task.sleep(for: pollInterval)
            }
        }
        checklist.fail(StartupStepID.checkOllamaRunning, message: "Ollama still isn't responding after starting it")
        phase = .failed(message: "Ollama still isn't responding after starting it")
    }

    private func performPullMissingModels() async {
        guard case .promptPullMissingModels(let missing) = phase else { return }
        phase = .pullingModels
        consoleLines = []
        for modelName in missing {
            guard hasSufficientDiskSpace() else {
                let stepID = StartupStepID.pullModel(modelName)
                checklist.appendStep(id: stepID, title: "Pull \(modelName)")
                checklist.fail(stepID, message: "Not enough free disk space")
                phase = .failed(message: "Not enough free disk space to download \(modelName). Free up space and try again.")
                return
            }
            let stepID = StartupStepID.pullModel(modelName)
            checklist.appendStep(id: stepID, title: "Pull \(modelName)")
            checklist.start(stepID)
            do {
                for await line in try commandRunner.run(.pullModel(name: modelName)) {
                    try Task.checkCancellation()
                    consoleLines.append(line.text)
                }
                try Task.checkCancellation()
                checklist.succeed(stepID)
            } catch is CancellationError {
                checklist.cancel(stepID)
                phase = .cancelled
                return
            } catch {
                checklist.fail(stepID, message: "\(error)")
                phase = .failed(message: "Couldn't pull \(modelName): \(error)")
                return
            }
        }
        checklist.succeed(StartupStepID.checkRequiredModels)
        phase = .ready
    }

    private func performPullOptionalModel(_ modelName: String) async {
        guard hasSufficientDiskSpace() else {
            optionalModelPullInProgress = nil
            phase = .failed(message: "Not enough free disk space to download \(modelName). Free up space and try again.")
            return
        }
        optionalModelPullInProgress = modelName
        consoleLines = []
        let stepID = StartupStepID.pullModel(modelName)
        checklist.appendStep(id: stepID, title: "Pull \(modelName)")
        checklist.start(stepID)
        do {
            for await line in try commandRunner.run(.pullModel(name: modelName)) {
                try Task.checkCancellation()
                consoleLines.append(line.text)
            }
            try Task.checkCancellation()
            checklist.succeed(stepID)
            optionalModelNamesAvailable.removeAll { $0 == modelName }
        } catch is CancellationError {
            checklist.cancel(stepID)
        } catch {
            checklist.fail(stepID, message: "\(error)")
        }
        optionalModelPullInProgress = nil
    }

    private func checkOllamaRunningThenModels() async {
        checklist.start(StartupStepID.checkOllamaRunning)
        switch await healthChecker.checkHealth() {
        case .unreachable:
            checklist.fail(StartupStepID.checkOllamaRunning, message: "Ollama isn't running")
            phase = .promptStartOllama
        case .reachable(let installedModelNames):
            checklist.succeed(StartupStepID.checkOllamaRunning)
            await checkRequiredModels(installedModelNames: installedModelNames)
        }
    }

    private func checkRequiredModels(installedModelNames: [String]) async {
        checklist.start(StartupStepID.checkRequiredModels)
        // Computed regardless of branch: even when required models are
        // missing now, `performPullMissingModels` only pulls those and
        // reaches `.ready` directly, so the optional-model offer needs to be
        // captured here, before any pulling happens.
        let installed = Set(installedModelNames)
        optionalModelNamesAvailable = manifest.optionalModelNames.filter { !installed.contains($0) }

        let missing = manifest.missingRequiredModels(installedModelNames: installedModelNames)
        if missing.isEmpty {
            checklist.succeed(StartupStepID.checkRequiredModels)
            phase = .ready
        } else {
            checklist.fail(StartupStepID.checkRequiredModels, message: "Missing: \(missing.joined(separator: ", "))")
            phase = .promptPullMissingModels(missing)
        }
    }
}
