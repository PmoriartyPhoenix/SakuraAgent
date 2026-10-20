import Testing
import Foundation
@testable import SakuraAgent

@MainActor
struct UpdateCheckCoordinatorTests {
    private func makeCoordinator(
        manifest: RequiredModelManifest,
        script: @escaping @Sendable ([String]) -> [String]
    ) -> UpdateCheckCoordinator {
        let processRunner = ScriptedProcessRunner(script: script)
        let commandRunner = AllowlistedCommandRunner(
            processRunner: processRunner,
            manifest: manifest,
            locateExecutable: { name in URL(fileURLWithPath: "/opt/homebrew/bin/\(name)") }
        )
        let updateChecker = UpdateChecker(commandRunner: commandRunner, manifest: manifest, isHomebrewInstalled: { true })
        return UpdateCheckCoordinator(updateChecker: updateChecker, commandRunner: commandRunner, manifest: manifest)
    }

    @Test func checkForUpdatesReportsUpToDateForAnEmptyManifestWithNothingOutdated() async {
        // `modelNamesToRecheck` is only ever empty when the manifest itself
        // is empty — Ollama has no cheap per-model version check (Phase 1),
        // so a non-empty manifest always has *something* to offer re-pulling.
        let coordinator = makeCoordinator(manifest: RequiredModelManifest(models: [])) { _ in [] }
        await coordinator.checkForUpdates()
        #expect(coordinator.phase == .upToDate)
    }

    @Test func checkForUpdatesReportsAvailableUpdatesWhenOllamaIsOutdated() async {
        let manifest = RequiredModelManifest(models: [ManifestModelEntry(name: "qwen3:8b", required: true)])
        let coordinator = makeCoordinator(manifest: manifest) { arguments in
            arguments == ["outdated", "ollama"] ? ["ollama (0.1.0) < 0.2.0"] : []
        }
        await coordinator.checkForUpdates()
        #expect(coordinator.phase == .updatesAvailable(ollamaUpdateAvailable: true, modelNamesToRecheck: ["qwen3:8b"]))
    }

    @Test func checkForUpdatesOffersModelRecheckEvenWithNoOllamaUpdate() async {
        let manifest = RequiredModelManifest(models: [ManifestModelEntry(name: "qwen3:8b", required: true)])
        let coordinator = makeCoordinator(manifest: manifest) { _ in [] }
        await coordinator.checkForUpdates()
        #expect(coordinator.phase == .updatesAvailable(ollamaUpdateAvailable: false, modelNamesToRecheck: ["qwen3:8b"]))
    }

    @Test func applyUpdatesRunsUpgradeThenPullsAndSucceeds() async {
        let manifest = RequiredModelManifest(models: [ManifestModelEntry(name: "qwen3:8b", required: true)])
        let coordinator = makeCoordinator(manifest: manifest) { arguments in
            arguments == ["outdated", "ollama"] ? ["ollama (0.1.0) < 0.2.0"] : ["ok"]
        }
        await coordinator.checkForUpdates()
        coordinator.applyUpdates(modelNames: ["qwen3:8b"])

        // `applyUpdates` starts its work in a detached `Task`, so `phase`
        // is still `.updatesAvailable` for a moment after this call
        // returns — wait for a terminal state rather than racing the
        // task's own first write to `phase`.
        for _ in 0..<1000 {
            guard coordinator.phase == .updatesAvailable(ollamaUpdateAvailable: true, modelNamesToRecheck: ["qwen3:8b"]) || coordinator.phase == .applyingUpdates else { break }
            await Task.yield()
        }

        #expect(coordinator.phase == .upToDate)
        #expect(coordinator.checklist.isComplete)
    }

    @Test func applyUpdatesWithNoOllamaUpdateOnlyPullsModels() async {
        let manifest = RequiredModelManifest(models: [ManifestModelEntry(name: "qwen3:8b", required: true)])
        let coordinator = makeCoordinator(manifest: manifest) { _ in ["ok"] }
        await coordinator.checkForUpdates()
        coordinator.applyUpdates(modelNames: ["qwen3:8b"])

        for _ in 0..<1000 {
            guard coordinator.phase == .updatesAvailable(ollamaUpdateAvailable: false, modelNamesToRecheck: ["qwen3:8b"]) || coordinator.phase == .applyingUpdates else { break }
            await Task.yield()
        }

        #expect(coordinator.phase == .upToDate)
        // Only the pull step ran — no "Upgrade Ollama" step was ever added.
        #expect(coordinator.checklist.steps.count == 1)
    }

    @Test func checkForUpdatesReportsFailureWhenHomebrewIsNotInstalled() async {
        let manifest = RequiredModelManifest(models: [])
        let processRunner = ScriptedProcessRunner { _ in [] }
        let commandRunner = AllowlistedCommandRunner(
            processRunner: processRunner,
            manifest: manifest,
            locateExecutable: { name in URL(fileURLWithPath: "/opt/homebrew/bin/\(name)") }
        )
        let updateChecker = UpdateChecker(commandRunner: commandRunner, manifest: manifest, isHomebrewInstalled: { false })
        let coordinator = UpdateCheckCoordinator(updateChecker: updateChecker, commandRunner: commandRunner)

        await coordinator.checkForUpdates()

        guard case .failed = coordinator.phase else {
            Issue.record("Expected .failed, got \(coordinator.phase)")
            return
        }
    }

    @Test func applyUpdatesFailsWhenAModelNameIsRejectedByTheCommandRunner() async {
        // The command runner validates `pullModel` names against its own
        // manifest; a checker reporting a name that manifest doesn't
        // contain simulates a real mid-step failure.
        let commandRunnerManifest = RequiredModelManifest(models: [])
        let processRunner = ScriptedProcessRunner { _ in [] }
        let commandRunner = AllowlistedCommandRunner(
            processRunner: processRunner,
            manifest: commandRunnerManifest,
            locateExecutable: { name in URL(fileURLWithPath: "/opt/homebrew/bin/\(name)") }
        )
        let checkerManifest = RequiredModelManifest(models: [ManifestModelEntry(name: "ghost-model", required: true)])
        let updateChecker = UpdateChecker(commandRunner: commandRunner, manifest: checkerManifest, isHomebrewInstalled: { true })
        let coordinator = UpdateCheckCoordinator(updateChecker: updateChecker, commandRunner: commandRunner)

        await coordinator.checkForUpdates()
        coordinator.applyUpdates(modelNames: ["ghost-model"])

        func isStillRunning(_ phase: UpdateCheckPhase) -> Bool {
            switch phase {
            case .updatesAvailable, .applyingUpdates: return true
            default: return false
            }
        }
        for _ in 0..<1000 {
            guard isStillRunning(coordinator.phase) else { break }
            await Task.yield()
        }

        guard case .failed = coordinator.phase else {
            Issue.record("Expected .failed, got \(coordinator.phase)")
            return
        }
    }

    @Test func installOptionalModelPullsItAndReachesUpToDate() async {
        let manifest = RequiredModelManifest(models: [ManifestModelEntry(name: "qwen3:4b", required: false)])
        let coordinator = makeCoordinator(manifest: manifest) { _ in ["ok"] }

        coordinator.installOptionalModel("qwen3:4b")

        for _ in 0..<1000 {
            guard coordinator.phase == .idle || coordinator.phase == .applyingUpdates else { break }
            await Task.yield()
        }

        #expect(coordinator.phase == .upToDate)
        #expect(coordinator.checklist.isComplete)
    }

    @Test func installOptionalModelRejectsANameNotInTheManifest() async {
        let manifest = RequiredModelManifest(models: [])
        let coordinator = makeCoordinator(manifest: manifest) { _ in ["ok"] }

        coordinator.installOptionalModel("ghost-model")

        for _ in 0..<1000 {
            guard coordinator.phase == .idle || coordinator.phase == .applyingUpdates else { break }
            await Task.yield()
        }

        guard case .failed = coordinator.phase else {
            Issue.record("Expected .failed, got \(coordinator.phase)")
            return
        }
    }

    @Test func coordinatorExposesTheManifestItWasGiven() {
        let manifest = RequiredModelManifest(models: [ManifestModelEntry(name: "qwen3:4b", required: false)])
        let coordinator = makeCoordinator(manifest: manifest) { _ in [] }
        #expect(coordinator.manifest.optionalModelNames == ["qwen3:4b"])
    }
}
