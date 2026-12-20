import Foundation
import Observation

/// Where the app's private SearXNG child process currently stands. Drives
/// `StartupCoordinator`'s checklist rows and `StartupStatusSectionView`.
nonisolated enum SearxngServiceStatus: Equatable, Sendable {
    case notInstalled
    case installing
    case starting
    case running
    case failed(message: String)
}

/// Owns the full lifecycle of the app's private SearXNG instance: checking
/// and performing the one-time install, starting the child process over a
/// Unix socket, and stopping it. Created once in `AppDelegate` (so
/// `applicationWillTerminate` can reach `stopSynchronously()` even though no
/// `Scene` owns it) and read from there by `SakuraAgentApp`.
@Observable
final class SearxngServiceController {
    private(set) var status: SearxngServiceStatus = .notInstalled
    private(set) var consoleLines: [String] = []
    /// `true` when the last install stopped because no Python 3.10+ was
    /// found. The UI then offers "Install Python with Homebrew" (if Homebrew
    /// exists) and a "How to get Python" explanation, instead of just failing.
    private(set) var pythonSetupNeeded = false
    /// The stages of the current install or start, in order, each with its
    /// own status — drives one progress circle per stage in the UI.
    private(set) var activeStages: [SearxngSetupStage] = []
    private(set) var stageStatuses: [SearxngSetupStage: SearxngStageStatus] = [:]

    /// Overall 0...1 progress across the active stages.
    func overallProgress(at now: Date = Date()) -> Double {
        guard !activeStages.isEmpty else { return 0 }
        let total = activeStages.reduce(0.0) { sum, stage in
            sum + (stageStatuses[stage] ?? .pending).fraction(at: now, expectedSeconds: stage.expectedSeconds)
        }
        return total / Double(activeStages.count)
    }

    private func beginStages(_ stages: [SearxngSetupStage]) {
        activeStages = stages
        stageStatuses = Dictionary(uniqueKeysWithValues: stages.map { ($0, SearxngStageStatus.pending) })
    }

    private func beginStage(_ stage: SearxngSetupStage, measuredFraction: Double? = nil) {
        stageStatuses[stage] = .running(startedAt: Date(), measuredFraction: measuredFraction)
    }

    private func finishStage(_ stage: SearxngSetupStage) { stageStatuses[stage] = .done }

    /// Marks whichever stage was running as failed.
    private func failRunningStage() {
        for (stage, status) in stageStatuses { if case .running = status { stageStatuses[stage] = .failed } }
    }

    /// Whether Homebrew is installed, i.e. whether the one-click Python
    /// install can be offered.
    var isHomebrewAvailable: Bool { commandRunner.isHomebrewAvailable }

    let paths: SearxngPaths
    private let commandRunner: SearxngCommandRunner
    private let installationChecker: SearxngInstallationChecker
    private let settingsWriter: SearxngSettingsWriter
    private let sourceDownloader: SearxngSourceDownloader
    private let launcherScriptPath: String

    /// The server runs via `Foundation.Process` directly rather than the
    /// `ProcessRunner` seam the one-shot install commands use: `stopSynchronously()`
    /// needs a real PID to signal and block on synchronously from
    /// `AppDelegate.applicationWillTerminate`, which `ProcessRunner`'s
    /// AsyncStream-only interface doesn't expose.
    private var serverProcess: Process?

    init(
        paths: SearxngPaths = SearxngPaths(),
        processRunner: any ProcessRunner = FoundationProcessRunner(),
        sourceDownloader: SearxngSourceDownloader = SearxngSourceDownloader(),
        settingsWriter: SearxngSettingsWriter? = nil,
        launcherScriptPath: String = Bundle.main.path(forResource: "searxng_launcher", ofType: "py") ?? "",
        commandRunner: SearxngCommandRunner? = nil
    ) {
        self.paths = paths
        let commandRunner = commandRunner ?? SearxngCommandRunner(processRunner: processRunner, paths: paths)
        self.commandRunner = commandRunner
        self.installationChecker = SearxngInstallationChecker(paths: paths, commandRunner: commandRunner)
        self.settingsWriter = settingsWriter ?? SearxngSettingsWriter(paths: paths)
        self.sourceDownloader = sourceDownloader
        self.launcherScriptPath = launcherScriptPath
    }

    /// A fresh transport per call, all pointed at the same stable socket
    /// path — cheap, and never goes stale across `restart()`.
    var transport: any SearxngTransport {
        UnixSocketHTTPTransport(socketPath: paths.socketURL.path)
    }

    func isInstalled() async -> Bool {
        await installationChecker.isInstalled()
    }

    /// Downloads the pinned source, provisions a venv, and installs SearXNG
    /// into it, then starts it. Only ever run after explicit user
    /// confirmation (`StartupCoordinator.userConfirmedInstallSearxng`), the
    /// same "prompt before any fix-it action" rule as installing Ollama.
    func install() async {
        status = .installing
        consoleLines = []
        pythonSetupNeeded = false
        beginStages(SearxngSetupStage.allCases)
        do {
            // Python is never installed behind the user's back: if it is
            // missing or too old, stop and offer the choices instead.
            beginStage(.checkPython)
            guard await checkPythonVersionOK() else {
                failRunningStage()
                pythonSetupNeeded = true
                status = .failed(message: appString("Search needs Python 3.10 or newer, which wasn't found"))
                return
            }
            finishStage(.checkPython)

            try? FileManager.default.removeItem(at: paths.sourceDirectory)
            try FileManager.default.createDirectory(at: paths.sourceDirectory, withIntermediateDirectories: true)
            beginStage(.downloadSource)
            let tarball = try await sourceDownloader.downloadPinnedSource()
            defer { try? FileManager.default.removeItem(at: tarball) }
            finishStage(.downloadSource)
            beginStage(.extractSource)
            try await runAndCollect(.extractSource(tarballURL: tarball))
            try SearxngSourceDownloader.pinnedCommit.write(to: paths.sourceVersionFile, atomically: true, encoding: .utf8)
            finishStage(.extractSource)

            beginStage(.createEnvironment)
            try await runAndCollect(.createVenv)
            finishStage(.createEnvironment)
            beginStage(.installTools)
            try await runAndCollect(.installBuildTools)
            finishStage(.installTools)
            beginStage(.installSearchEngine)
            try await runAndCollect(.installSearxng)
            finishStage(.installSearchEngine)

            await start()
        } catch is CancellationError {
            failRunningStage()
            status = .failed(message: appString("Installation cancelled"))
        } catch {
            failRunningStage()
            status = .failed(message: "\(error)")
        }
    }

    /// Checks Python before any install is attempted, so the startup row can
    /// show the Homebrew / "how to get Python" help right away instead of
    /// only after a failed install. Returns whether Python is suitable.
    @discardableResult
    func refreshPythonAvailability() async -> Bool {
        let isSuitable = await checkPythonVersionOK()
        pythonSetupNeeded = !isSuitable
        return isSuitable
    }

    /// The "Install Python with Homebrew" button: installs `python@3.13`, then
    /// carries on with the SearXNG install if that produced a suitable Python.
    func installPythonWithHomebrewThenInstall() async {
        guard isHomebrewAvailable else {
            pythonSetupNeeded = true
            status = .failed(message: appString("Homebrew isn't installed, so Python can't be installed this way"))
            return
        }
        status = .installing
        consoleLines = []
        do {
            try await runAndCollect(.installHomebrewPython)
        } catch is CancellationError {
            status = .failed(message: appString("Installation cancelled"))
            return
        } catch {
            pythonSetupNeeded = true
            status = .failed(message: appString("Homebrew couldn't install Python: \(String(describing: error))"))
            return
        }
        await install()
    }

    /// Idempotent: a no-op if already running or in the middle of starting.
    func start() async {
        guard status != .running, status != .starting else { return }
        // Part of an install: its stages are already listed. Standalone start: just the start stages.
        let isPartOfInstall = status == .installing
        status = .starting
        consoleLines = []
        if !isPartOfInstall { beginStages(SearxngSetupStage.startStages) }
        do {
            guard FileManager.default.isExecutableFile(atPath: paths.venvPythonURL.path) else {
                status = .notInstalled
                return
            }
            guard !launcherScriptPath.isEmpty else {
                status = .failed(message: appString("Missing bundled search engine launcher script"))
                return
            }
            beginStage(.prepareSettings)
            try settingsWriter.write()
            try FileManager.default.createDirectory(at: paths.runDirectory, withIntermediateDirectories: true)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: paths.runDirectory.path)
            try? FileManager.default.removeItem(at: paths.socketURL)
            finishStage(.prepareSettings)

            beginStage(.launch)
            try launchServerProcess()
            finishStage(.launch)

            beginStage(.waitForResponse, measuredFraction: 0)
            if await pollHealth() {
                finishStage(.waitForResponse)
                status = .running
            } else {
                failRunningStage()
                status = .failed(message: appString("Search engine didn't respond after starting"))
            }
        } catch {
            failRunningStage()
            status = .failed(message: "\(error)")
        }
    }

    func restart() async {
        stopSynchronously()
        await start()
    }

    /// Blocking by design — called from `AppDelegate.applicationWillTerminate`,
    /// which needs the child actually gone before the app process itself
    /// exits, not just a signal sent. The launcher script's own watchdog
    /// thread is the backstop for force-quit/crash, where no hook runs at
    /// all; this is the fast path for a normal quit.
    func stopSynchronously() {
        defer {
            serverProcess = nil
            try? FileManager.default.removeItem(at: paths.socketURL)
            status = .notInstalled
        }
        guard let process = serverProcess, process.isRunning else { return }
        process.terminate()
        let deadline = Date().addingTimeInterval(2)
        while process.isRunning, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        if process.isRunning {
            kill(process.processIdentifier, SIGKILL)
        }
    }

    private func checkPythonVersionOK() async -> Bool {
        guard let stream = try? commandRunner.run(.checkPythonVersion) else { return false }
        var sawOK = false
        for await line in stream where line.stream == .standardOutput && line.text.contains("ok") {
            sawOK = true
        }
        return sawOK
    }

    private func runAndCollect(_ command: SearxngCommand) async throws {
        let stream = try commandRunner.run(command)
        for await line in stream {
            try Task.checkCancellation()
            consoleLines.append(line.text)
        }
        try Task.checkCancellation()
    }

    private func launchServerProcess() throws {
        let process = Process()
        process.executableURL = paths.venvPythonURL
        process.arguments = [launcherScriptPath, paths.settingsFile.path, paths.socketURL.path]
        process.environment = ChildProcessEnvironment.scrubbed()

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe
        stdoutPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            Self.forwardOutput(handle, to: self)
        }
        stderrPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            Self.forwardOutput(handle, to: self)
        }
        process.terminationHandler = { _ in
            stdoutPipe.fileHandleForReading.readabilityHandler = nil
            stderrPipe.fileHandleForReading.readabilityHandler = nil
        }

        try process.run()
        serverProcess = process
    }

    /// `nonisolated` because `FileHandle.readabilityHandler` fires on an
    /// arbitrary background queue, not the main actor — the actual mutation
    /// below hops back to `@MainActor` via `Task`.
    private nonisolated static func forwardOutput(_ handle: FileHandle, to controller: SearxngServiceController?) {
        let data = handle.availableData
        guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        Task { @MainActor in
            controller?.consoleLines.append(contentsOf: lines)
        }
    }

    private func pollHealth(attempts: Int = 60, interval: Duration = .milliseconds(500)) async -> Bool {
        for attempt in 0..<attempts {
            if let result = try? await transport.get(path: "/healthz", queryItems: []), (200...299).contains(result.statusCode) {
                return true
            }
            // Real progress for the "wait" circle: attempts used so far.
            stageStatuses[.waitForResponse] = .running(startedAt: Date(), measuredFraction: Double(attempt + 1) / Double(attempts))
            if attempt < attempts - 1 {
                try? await Task.sleep(for: interval)
            }
        }
        return false
    }
}
