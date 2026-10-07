import Foundation
import Observation

/// Watches Ollama's reachability while the main window is active, so a
/// drop mid-chat surfaces an error banner with a one-click restart rather
/// than failing silently inside ManifoldKit's own error handling (plan:
/// "Error banners for Ollama dropping mid-chat, with a one-click restart
/// prompt"). Reuses Phase 1's `OllamaServiceHealthChecker` and
/// `HomebrewServiceLauncher` rather than building a second health-check
/// path.
@MainActor
@Observable
final class OllamaConnectionMonitor {
    private(set) var isReachable = true
    private(set) var isRestarting = false

    private let healthChecker: OllamaServiceHealthChecker
    private let homebrewLauncher: HomebrewServiceLauncher
    private let pollInterval: Duration
    private var pollTask: Task<Void, Never>?

    init(
        healthChecker: OllamaServiceHealthChecker = OllamaServiceHealthChecker(),
        homebrewLauncher: HomebrewServiceLauncher,
        pollInterval: Duration = .seconds(15)
    ) {
        self.healthChecker = healthChecker
        self.homebrewLauncher = homebrewLauncher
        self.pollInterval = pollInterval
    }

    /// Call when the main window appears; cancels any previous polling loop.
    func startMonitoring() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.checkOnce()
                try? await Task.sleep(for: self?.pollInterval ?? .seconds(15))
            }
        }
    }

    /// Call when the main window disappears.
    func stopMonitoring() {
        pollTask?.cancel()
        pollTask = nil
    }

    func checkOnce() async {
        switch await healthChecker.checkHealth() {
        case .reachable:
            isReachable = true
        case .unreachable:
            isReachable = false
        }
    }

    /// The error banner's one-click restart action.
    func restart() async {
        guard !isRestarting else { return }
        isRestarting = true
        defer { isRestarting = false }
        do {
            for await _ in try homebrewLauncher.startOllamaService() {}
        } catch {
            // Leave `isReachable` as-is; the next poll tick reports the
            // real state rather than this call guessing at it.
            return
        }
        await checkOnce()
    }
}
