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
        launcherScriptPath: String = Bundle.main.path(forResource: "searxng_launcher", ofType: "py") ?? ""
    ) {
        self.paths = paths
        self.commandRunner = SearxngCommandRunner(processRunner: processRunner, paths: paths)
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
        do {
            guard await ensureSuitablePython3() else {
                status = .failed(message: String(localized: "No python3 (3.10 or newer) found, even after trying to install one with Homebrew"))
                return
            }

            try? FileManager.default.removeItem(at: paths.sourceDirectory)
            try FileManager.default.createDirectory(at: paths.sourceDirectory, withIntermediateDirectories: true)
            let tarball = try await sourceDownloader.downloadPinnedSource()
            defer { try? FileManager.default.removeItem(at: tarball) }
            try await runAndCollect(.extractSource(tarballURL: tarball))
            try SearxngSourceDownloader.pinnedCommit.write(to: paths.sourceVersionFile, atomically: true, encoding: .utf8)

            try await runAndCollect(.createVenv)
            try await runAndCollect(.installBuildTools)
            try await runAndCollect(.installSearxng)

            await start()
        } catch is CancellationError {
            status = .failed(message: String(localized: "Installation cancelled"))
        } catch {
            status = .failed(message: "\(error)")
        }
    }

    /// Idempotent: a no-op if already running or in the middle of starting.
    func start() async {
        guard status != .running, status != .starting else { return }
        status = .starting
        consoleLines = []
        do {
            guard FileManager.default.isExecutableFile(atPath: paths.venvPythonURL.path) else {
                status = .notInstalled
                return
            }
            guard !launcherScriptPath.isEmpty else {
                status = .failed(message: String(localized: "Missing bundled search engine launcher script"))
                return
            }
            try settingsWriter.write()
            try FileManager.default.createDirectory(at: paths.runDirectory, withIntermediateDirectories: true)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: paths.runDirectory.path)
            try? FileManager.default.removeItem(at: paths.socketURL)

            try launchServerProcess()

            if await pollHealth() {
                status = .running
            } else {
                status = .failed(message: String(localized: "Search engine didn't respond after starting"))
            }
        } catch {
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

    private func ensureSuitablePython3() async -> Bool {
        if await checkPythonVersionOK() { return true }
        try? await runAndCollect(.installHomebrewPython)
        return await checkPythonVersionOK()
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
            if attempt < attempts - 1 {
                try? await Task.sleep(for: interval)
            }
        }
        return false
    }
}
