import Foundation
import Observation

/// The app's own private Ollama: installs a verified copy into the user's
/// Application Support folder, runs it on a per-user loopback port with models
/// in the shared folder, and stops it when the app quits. Needs no Homebrew
/// and no access to anything another account owns.
///
/// Created once in `AppDelegate` so `applicationWillTerminate` can stop the
/// server even though no window owns it.
@MainActor
@Observable
final class EmbeddedOllamaRuntime: OllamaRuntimeManaging {
    let managesServerProcess = true
    private(set) var installedVersion: String?
    /// Newest version found by the last `isUpdateAvailable()` call, for Settings.
    private(set) var latestAvailableVersion: String?
    private(set) var isServerRunning = false

    let paths: EmbeddedOllamaPaths
    private let installer: EmbeddedOllamaInstaller
    private let releaseFetcher: any EmbeddedOllamaReleaseFetching
    private let launcher: any OllamaServerProcessLaunching
    private let sharedModelsPreparer: SharedModelsFolderPreparer
    private let readinessProbe: @Sendable () async -> Bool
    private let readinessAttempts: Int
    private let readinessInterval: Duration
    private var serverProcess: (any OllamaServerProcessHandle)?
    /// The models folder the server uses: the shared one, or this user's own when the
    /// shared one can't be written to. Settled by `start()`.
    private(set) var activeModelsDirectory: URL

    init(
        paths: EmbeddedOllamaPaths = EmbeddedOllamaPaths(),
        installer: EmbeddedOllamaInstaller? = nil,
        releaseFetcher: any EmbeddedOllamaReleaseFetching = GitHubEmbeddedOllamaReleaseFetcher(),
        launcher: any OllamaServerProcessLaunching = FoundationOllamaServerProcessLauncher(),
        sharedModelsPreparer: SharedModelsFolderPreparer? = nil,
        readinessProbe: (@Sendable () async -> Bool)? = nil,
        readinessAttempts: Int = 40,
        readinessInterval: Duration = .milliseconds(500)
    ) {
        self.paths = paths
        self.installer = installer ?? EmbeddedOllamaInstaller(paths: paths)
        self.releaseFetcher = releaseFetcher
        self.launcher = launcher
        self.sharedModelsPreparer = sharedModelsPreparer ?? SharedModelsFolderPreparer(paths: paths)
        self.readinessProbe = readinessProbe ?? { await Self.serverAnswers(at: paths.serverURL) }
        self.readinessAttempts = readinessAttempts
        self.readinessInterval = readinessInterval
        self.installedVersion = paths.installedVersion
        self.activeModelsDirectory = paths.modelsDirectory
    }

    var isInstalled: Bool { installedVersion != nil }

    /// The exact environment the server gets — see `FoundationOllamaServerProcessLauncher`.
    func serverEnvironment() -> [String: String] {
        [
            "HOME": FileManager.default.homeDirectoryForCurrentUser.path,
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "TMPDIR": NSTemporaryDirectory(),
            // Loopback only, on this user's own port.
            "OLLAMA_HOST": paths.hostAddress,
            "OLLAMA_MODELS": activeModelsDirectory.path,
        ]
    }

    func install(report: @escaping @Sendable (OllamaInstallEvent) -> Void) async throws {
        let release = await releaseFetcher.latestRelease() ?? .pinned
        try await installer.install(release, report: report)
        installedVersion = paths.installedVersion
    }

    func start() async throws {
        if isServerRunning, serverProcess?.isRunning == true { return }
        guard let program = paths.installedBinaryURL else { throw OllamaRuntimeError.launchFailed(appString("Ollama isn't installed")) }

        // Every launch: make sure the shared folder exists and pick up any models
        // a standalone Ollama on this Mac has downloaded since last time.
        do {
            activeModelsDirectory = try sharedModelsPreparer.prepare().modelsDirectory
        } catch {
            throw OllamaRuntimeError.launchFailed(error.localizedDescription)
        }

        // A server this user already started (for example before the app was
        // force-quit) is reused rather than fighting it for the port.
        if await readinessProbe() {
            isServerRunning = true
            return
        }

        do {
            serverProcess = try launcher.launch(
                program: program,
                environment: serverEnvironment(),
                logFile: paths.root.appendingPathComponent("server.log")
            )
        } catch {
            throw OllamaRuntimeError.launchFailed(error.localizedDescription)
        }

        for attempt in 0..<readinessAttempts {
            if await readinessProbe() {
                isServerRunning = true
                return
            }
            // A server that already exited will never answer; stop waiting.
            if serverProcess?.isRunning == false { break }
            if attempt < readinessAttempts - 1 { try? await Task.sleep(for: readinessInterval) }
        }
        stopSynchronously()
        throw OllamaRuntimeError.serverDidNotBecomeReady
    }

    func isUpdateAvailable() async -> Bool {
        guard let installedVersion, let latest = await releaseFetcher.latestRelease() else { return false }
        latestAvailableVersion = latest.version
        return OllamaVersionComparison.isNewer(latest.version, than: installedVersion)
    }

    func updateToLatest(report: @escaping @Sendable (OllamaInstallEvent) -> Void) async throws {
        guard let latest = await releaseFetcher.latestRelease() else { throw OllamaRuntimeError.noReleaseAvailable }
        let wasRunning = isServerRunning
        try await installer.install(latest, report: report)
        installedVersion = paths.installedVersion
        // The old process still runs the previous program; restart onto the new one.
        if wasRunning {
            stopSynchronously()
            try await start()
        }
    }

    func stopSynchronously() {
        serverProcess?.terminateAndWait(timeout: 3)
        serverProcess = nil
        isServerRunning = false
    }

    /// `true` when Ollama answers `/api/version` at `url`.
    private static func serverAnswers(at url: URL) async -> Bool {
        var request = URLRequest(url: url.appendingPathComponent("api/version"))
        request.timeoutInterval = 2
        guard let (_, response) = try? await URLSession.shared.data(for: request) else { return false }
        return (response as? HTTPURLResponse)?.statusCode == 200
    }
}
