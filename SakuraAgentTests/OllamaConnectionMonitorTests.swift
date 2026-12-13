import Testing
import Foundation
@testable import SakuraAgent

struct OllamaConnectionMonitorTests {
    @Test @MainActor func startsReachableByDefaultBeforeAnyCheck() {
        let monitor = OllamaConnectionMonitor(
            healthChecker: OllamaServiceHealthChecker(modelListing: FakeOllamaModelListing(behavior: .succeed(modelNames: []))),
            ollamaRuntime: FakeOllamaRuntime()
        )
        #expect(monitor.isReachable)
    }

    @Test @MainActor func checkOnceReflectsAnUnreachableServer() async {
        let monitor = OllamaConnectionMonitor(
            healthChecker: OllamaServiceHealthChecker(modelListing: FakeOllamaModelListing(behavior: .fail)),
            ollamaRuntime: FakeOllamaRuntime()
        )
        await monitor.checkOnce()
        #expect(!monitor.isReachable)
    }

    @Test @MainActor func checkOnceReflectsARecoveredServer() async {
        let monitor = OllamaConnectionMonitor(
            healthChecker: OllamaServiceHealthChecker(modelListing: FakeOllamaModelListing(behavior: .succeed(modelNames: ["qwen3:8b"]))),
            ollamaRuntime: FakeOllamaRuntime()
        )
        await monitor.checkOnce()
        #expect(monitor.isReachable)
    }

    @Test @MainActor func startMonitoringPollsAtLeastOnce() async throws {
        let monitor = OllamaConnectionMonitor(
            healthChecker: OllamaServiceHealthChecker(modelListing: FakeOllamaModelListing(behavior: .fail)),
            ollamaRuntime: FakeOllamaRuntime(),
            pollInterval: .seconds(60)
        )
        monitor.startMonitoring()
        try await Task.sleep(for: .milliseconds(50))
        monitor.stopMonitoring()
        #expect(!monitor.isReachable)
    }

    @Test @MainActor func restartIsANoOpWhileAlreadyRestarting() async {
        let runtime = FakeOllamaRuntime()
        let monitor = OllamaConnectionMonitor(
            healthChecker: OllamaServiceHealthChecker(modelListing: FakeOllamaModelListing(behavior: .succeed(modelNames: []))),
            ollamaRuntime: runtime
        )
        async let first = monitor.restart()
        async let second = monitor.restart()
        _ = await (first, second)
        #expect(!monitor.isRestarting)
    }

    @Test @MainActor func restartStartsTheRuntimeAndRechecks() async {
        let runtime = FakeOllamaRuntime()
        let monitor = OllamaConnectionMonitor(
            healthChecker: OllamaServiceHealthChecker(modelListing: FakeOllamaModelListing(behavior: .succeed(modelNames: []))),
            ollamaRuntime: runtime
        )

        await monitor.restart()

        #expect(runtime.startCount == 1)
        #expect(monitor.isReachable)
        #expect(!monitor.isRestarting)
    }

    @Test @MainActor func aFailedRestartLeavesReachabilityToTheNextPoll() async {
        let runtime = FakeOllamaRuntime()
        runtime.startError = OllamaRuntimeError.serverDidNotBecomeReady
        let monitor = OllamaConnectionMonitor(
            healthChecker: OllamaServiceHealthChecker(modelListing: FakeOllamaModelListing(behavior: .fail)),
            ollamaRuntime: runtime
        )
        await monitor.checkOnce()

        await monitor.restart()

        #expect(!monitor.isReachable)
        #expect(!monitor.isRestarting)
    }
}
