import Foundation
@testable import SakuraAgent

/// Stand-in for the Ollama runtime so tests never download or launch anything.
@MainActor
final class FakeOllamaRuntime: OllamaRuntimeManaging {
    var managesServerProcess: Bool
    var isInstalled: Bool
    var installedVersion: String? = "1.0.0"
    var updateAvailable = false
    var installError: (any Error)?
    var startError: (any Error)?
    var updateError: (any Error)?
    private(set) var installCount = 0
    private(set) var startCount = 0
    private(set) var updateCount = 0
    private(set) var stopCount = 0

    init(managesServerProcess: Bool = true, isInstalled: Bool = true) {
        self.managesServerProcess = managesServerProcess
        self.isInstalled = isInstalled
    }

    func install(report: @escaping @Sendable (OllamaInstallEvent) -> Void) async throws {
        installCount += 1
        if let installError { throw installError }
        report(.message("installed"))
        isInstalled = true
    }

    func start() async throws {
        startCount += 1
        if let startError { throw startError }
    }

    func isUpdateAvailable() async -> Bool { updateAvailable }

    func updateToLatest(report: @escaping @Sendable (OllamaInstallEvent) -> Void) async throws {
        updateCount += 1
        if let updateError { throw updateError }
        report(.message("updated"))
        updateAvailable = false
    }

    func stopSynchronously() { stopCount += 1 }
}
