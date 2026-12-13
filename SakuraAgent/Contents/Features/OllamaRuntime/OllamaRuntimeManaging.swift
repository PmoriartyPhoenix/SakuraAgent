import Foundation

/// What an install or update reports while it runs.
nonisolated enum OllamaInstallEvent: Equatable, Sendable {
    /// A line for the install console.
    case message(String)
    /// How far along the whole install is (0...1), from real bytes received.
    case progress(Double)
}

/// What the startup flow, the connection banner and Settings need from
/// "whatever is providing Ollama": the app's own built-in server, or an
/// external one the user runs. Keeps those callers free of any package
/// manager or process details.
@MainActor
protocol OllamaRuntimeManaging: AnyObject {
    /// `true` when this app installs, starts and stops the server itself.
    var managesServerProcess: Bool { get }
    var isInstalled: Bool { get }
    /// The installed server version, when known.
    var installedVersion: String? { get }
    /// Downloads and verifies the server. `report` receives console lines and real progress.
    func install(report: @escaping @Sendable (OllamaInstallEvent) -> Void) async throws
    /// Starts the server and returns once it answers.
    func start() async throws
    /// `true` when a newer server release than the installed one exists.
    func isUpdateAvailable() async -> Bool
    /// Installs the newest release and restarts the server if it was running.
    func updateToLatest(report: @escaping @Sendable (OllamaInstallEvent) -> Void) async throws
    /// Stops a server this app started. Called while the app quits.
    func stopSynchronously()
}

nonisolated enum OllamaRuntimeError: Error, Equatable, LocalizedError {
    /// External mode: the address saved in Settings isn't answering, and the
    /// app doesn't start servers it didn't install.
    case externalServerNotManaged
    case noReleaseAvailable
    case serverDidNotBecomeReady
    case launchFailed(String)

    var errorDescription: String? {
        switch self {
        case .externalServerNotManaged:
            return appString("SakuraAgent only connects to this Ollama server; start it yourself or switch to the built-in server in Settings")
        case .noReleaseAvailable:
            return appString("Couldn't find a newer Ollama release to download")
        case .serverDidNotBecomeReady:
            return appString("The built-in Ollama didn't start answering in time")
        case .launchFailed(let reason):
            return appString("The built-in Ollama couldn't be launched: \(reason)")
        }
    }
}

/// Stand-in used in external mode: the user's own server is never installed,
/// started, stopped or updated by this app.
@MainActor
final class ExternalOllamaRuntime: OllamaRuntimeManaging {
    let managesServerProcess = false
    let isInstalled = true
    let installedVersion: String? = nil

    func install(report: @escaping @Sendable (OllamaInstallEvent) -> Void) async throws {}
    func start() async throws { throw OllamaRuntimeError.externalServerNotManaged }
    func isUpdateAvailable() async -> Bool { false }
    func updateToLatest(report: @escaping @Sendable (OllamaInstallEvent) -> Void) async throws {}
    func stopSynchronously() {}
}
