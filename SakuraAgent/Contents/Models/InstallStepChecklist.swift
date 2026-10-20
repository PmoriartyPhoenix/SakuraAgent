import Foundation
import Observation

/// Where one checklist step currently stands. `nonisolated` so its
/// `Equatable` conformance can be used from a nonisolated context (for
/// example `#expect`'s macro-expanded comparison code) — without this,
/// this project's `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` setting
/// would implicitly isolate the conformance to the main actor, which
/// Swift 6 mode rejects when the comparison itself happens off-MainActor.
nonisolated enum InstallStepState: Equatable, Sendable {
    case pending
    case running
    case succeeded
    case failed(message: String)
    case cancelled
}

/// One row in the startup/install checklist (for example "Check Homebrew",
/// "Start service", "Pull qwen3:8b").
nonisolated struct InstallStep: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    var state: InstallStepState = .pending
}

/// Ordered list of startup/install steps, shared by `SplashScreenView` (shown
/// on every launch) and `InstallProgressConsoleView` (shown when an install
/// or update action needs to run). Observable so both views update live as
/// `StartupCoordinator` drives steps through their states.
@Observable
final class InstallStepChecklist {
    private(set) var steps: [InstallStep]

    init(steps: [InstallStep]) {
        self.steps = steps
    }

    func start(_ id: String) {
        update(id) { $0.state = .running }
    }

    func succeed(_ id: String) {
        update(id) { $0.state = .succeeded }
    }

    func fail(_ id: String, message: String) {
        update(id) { $0.state = .failed(message: message) }
    }

    func cancel(_ id: String) {
        update(id) { $0.state = .cancelled }
    }

    /// Adds a step at the end, for actions only known once a check fails
    /// (for example one "Pull <model>" row per missing required model).
    /// No-op if a step with this `id` already exists.
    func appendStep(id: String, title: String) {
        guard !steps.contains(where: { $0.id == id }) else { return }
        steps.append(InstallStep(id: id, title: title))
    }

    /// Resets every step back to `.pending`, for Retry.
    func reset() {
        for index in steps.indices {
            steps[index].state = .pending
        }
    }

    var isComplete: Bool {
        steps.allSatisfy { $0.state == .succeeded }
    }

    var hasFailure: Bool {
        steps.contains { if case .failed = $0.state { return true } else { return false } }
    }

    private func update(_ id: String, _ mutate: (inout InstallStep) -> Void) {
        guard let index = steps.firstIndex(where: { $0.id == id }) else { return }
        mutate(&steps[index])
    }
}
