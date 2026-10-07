import Testing
import Foundation
@testable import SakuraAgent

struct OllamaConnectionMonitorTests {
    private let manifest = RequiredModelManifest(models: [])

    private func makeLauncher(script: @escaping @Sendable ([String]) -> [String]) -> HomebrewServiceLauncher {
        let processRunner = ScriptedProcessRunner(script: script)
        let commandRunner = AllowlistedCommandRunner(
            processRunner: processRunner,
            manifest: manifest,
            locateExecutable: { name in URL(fileURLWithPath: "/opt/homebrew/bin/\(name)") }
        )
        return HomebrewServiceLauncher(commandRunner: commandRunner)
    }

    @Test @MainActor func startsReachableByDefaultBeforeAnyCheck() {
        let monitor = OllamaConnectionMonitor(
            healthChecker: OllamaServiceHealthChecker(modelListing: FakeOllamaModelListing(behavior: .succeed(modelNames: []))),
            homebrewLauncher: makeLauncher { _ in [] }
        )
        #expect(monitor.isReachable)
    }

    @Test @MainActor func checkOnceReflectsAnUnreachableServer() async {
        let monitor = OllamaConnectionMonitor(
            healthChecker: OllamaServiceHealthChecker(modelListing: FakeOllamaModelListing(behavior: .fail)),
            homebrewLauncher: makeLauncher { _ in [] }
        )
        await monitor.checkOnce()
        #expect(!monitor.isReachable)
    }

    @Test @MainActor func checkOnceReflectsARecoveredServer() async {
        let monitor = OllamaConnectionMonitor(
            healthChecker: OllamaServiceHealthChecker(modelListing: FakeOllamaModelListing(behavior: .succeed(modelNames: ["qwen3:8b"]))),
            homebrewLauncher: makeLauncher { _ in [] }
        )
        await monitor.checkOnce()
        #expect(monitor.isReachable)
    }

    @Test @MainActor func startMonitoringPollsAtLeastOnce() async throws {
        let monitor = OllamaConnectionMonitor(
            healthChecker: OllamaServiceHealthChecker(modelListing: FakeOllamaModelListing(behavior: .fail)),
            homebrewLauncher: makeLauncher { _ in [] },
            pollInterval: .seconds(60)
        )
        monitor.startMonitoring()
        try await Task.sleep(for: .milliseconds(50))
        monitor.stopMonitoring()
        #expect(!monitor.isReachable)
    }

    @Test @MainActor func restartIsANoOpWhileAlreadyRestarting() async {
        let monitor = OllamaConnectionMonitor(
            healthChecker: OllamaServiceHealthChecker(modelListing: FakeOllamaModelListing(behavior: .succeed(modelNames: []))),
            homebrewLauncher: makeLauncher { _ in [] }
        )
        async let first = monitor.restart()
        async let second = monitor.restart()
        _ = await (first, second)
        #expect(!monitor.isRestarting)
    }

    @Test @MainActor func restartRunsTheStartServiceCommandAndRechecks() async {
        let processRunner = ScriptedProcessRunner { _ in [] }
        let commandRunner = AllowlistedCommandRunner(
            processRunner: processRunner,
            manifest: manifest,
            locateExecutable: { name in URL(fileURLWithPath: "/opt/homebrew/bin/\(name)") }
        )
        let monitor = OllamaConnectionMonitor(
            healthChecker: OllamaServiceHealthChecker(modelListing: FakeOllamaModelListing(behavior: .succeed(modelNames: []))),
            homebrewLauncher: HomebrewServiceLauncher(commandRunner: commandRunner)
        )

        await monitor.restart()

        #expect(processRunner.invocations == [["services", "start", "ollama"]])
        #expect(monitor.isReachable)
        #expect(!monitor.isRestarting)
    }
}
