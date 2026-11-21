import Testing
import Foundation
@testable import SakuraAgent

@MainActor
struct RuntimeUpgradeCoordinatorTests {
    private let manifest = RequiredModelManifest(models: [ManifestModelEntry(name: "qwen3:8b", required: true)])
    private let nodeUpdate = RuntimeComponentUpdate(id: "brew.node", title: "Node.js", detail: "newer", upgrade: .brewUpgrade(formula: "node"))
    private let informational = RuntimeComponentUpdate(id: "pip.searxng", title: "Search engine packages", detail: "3 newer", upgrade: nil)

    private func makeCommandRunner(script: @escaping @Sendable ([String]) -> [String] = { _ in [] }) -> AllowlistedCommandRunner {
        AllowlistedCommandRunner(
            processRunner: ScriptedProcessRunner(script: script),
            manifest: manifest,
            locateExecutable: { name in URL(fileURLWithPath: "/opt/homebrew/bin/\(name)") }
        )
    }

    private func makeStartupCoordinator(updater: FakeRuntimeDependencyUpdater, ollamaOutdated: Bool) -> StartupCoordinator {
        let commandRunner = makeCommandRunner { arguments in
            arguments == ["outdated", "ollama"] && ollamaOutdated ? ["ollama (0.1.0) < 0.2.0"] : []
        }
        let searxng = SearxngServiceController(
            paths: SearxngPaths(root: FileManager.default.temporaryDirectory.appendingPathComponent("upgrade-tests-\(UUID().uuidString)")),
            processRunner: FakeProcessRunner()
        )
        return StartupCoordinator(
            healthChecker: OllamaServiceHealthChecker(modelListing: FakeOllamaModelListing(behavior: .succeed(modelNames: ["qwen3:8b"]))),
            homebrewLauncher: HomebrewServiceLauncher(commandRunner: commandRunner, isHomebrewInstalled: { true }),
            commandRunner: commandRunner,
            manifest: manifest,
            searxngService: searxng,
            runtimeUpdater: updater,
            updateChecker: UpdateChecker(commandRunner: commandRunner, manifest: manifest, isHomebrewInstalled: { true }),
            stepPacingDelay: .zero
        )
    }

    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<400 {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    // MARK: - Startup offer

    @Test func startupOffersAnUpgradeForOutdatedOllamaAndRuntimeTools() async {
        let coordinator = makeStartupCoordinator(updater: FakeRuntimeDependencyUpdater(updates: [nodeUpdate, informational]), ollamaOutdated: true)
        #expect(!coordinator.hasFinishedUpdateCheck)

        await coordinator.checkForOllamaUpdatesIfNeeded()

        #expect(coordinator.hasFinishedUpdateCheck)
        #expect(coordinator.isUpgradeOffered)
        // Informational entries are not part of the Upgrade button.
        #expect(coordinator.upgradeOfferSummary == ["Ollama", "Node.js"])
    }

    @Test func nothingOutdatedOffersNothing() async {
        let coordinator = makeStartupCoordinator(updater: FakeRuntimeDependencyUpdater(updates: [informational]), ollamaOutdated: false)
        await coordinator.checkForOllamaUpdatesIfNeeded()
        #expect(coordinator.hasFinishedUpdateCheck)
        #expect(!coordinator.isUpgradeOffered)
    }

    @Test func confirmingTheUpgradeRunsEveryUpgradeActionAndClearsTheOffer() async {
        let updater = FakeRuntimeDependencyUpdater(updates: [nodeUpdate, informational])
        let coordinator = makeStartupCoordinator(updater: updater, ollamaOutdated: true)
        await coordinator.checkForOllamaUpdatesIfNeeded()

        coordinator.userConfirmedUpgrade()
        await waitUntil { !coordinator.isUpgradeOffered && !coordinator.isUpgradeInProgress }

        #expect(updater.ranCommands == [.brewUpgrade(formula: "node")])
        #expect(!coordinator.isUpgradeOffered)
        #expect(coordinator.checklist.steps.contains { $0.id == "upgradeDependencies" && $0.state == .succeeded })
    }

    @Test func upgradeDoesNothingUntilOffered() {
        let coordinator = makeStartupCoordinator(updater: FakeRuntimeDependencyUpdater(updates: [nodeUpdate]), ollamaOutdated: false)
        coordinator.userConfirmedUpgrade()
        #expect(!coordinator.isUpgradeInProgress)
    }

    // MARK: - Settings flow

    private func makeUpdateCoordinator(updater: FakeRuntimeDependencyUpdater) -> UpdateCheckCoordinator {
        let commandRunner = makeCommandRunner { _ in ["ok"] }
        return UpdateCheckCoordinator(
            updateChecker: UpdateChecker(commandRunner: commandRunner, manifest: RequiredModelManifest(models: []), isHomebrewInstalled: { true }),
            commandRunner: commandRunner,
            manifest: RequiredModelManifest(models: []),
            runtimeUpdater: updater
        )
    }

    @Test func settingsCheckSurfacesRuntimeUpdatesEvenWithNothingElseOutdated() async {
        let coordinator = makeUpdateCoordinator(updater: FakeRuntimeDependencyUpdater(updates: [nodeUpdate]))
        await coordinator.checkForUpdates()
        #expect(coordinator.runtimeUpdates == [nodeUpdate])
        #expect(coordinator.phase == .updatesAvailable(ollamaUpdateAvailable: false, modelNamesToRecheck: []))
    }

    @Test func settingsApplyUpgradesRuntimeToolsThenFinishes() async {
        let updater = FakeRuntimeDependencyUpdater(updates: [nodeUpdate, informational])
        let coordinator = makeUpdateCoordinator(updater: updater)
        await coordinator.checkForUpdates()

        coordinator.applyUpdates(modelNames: [])
        await waitUntil { coordinator.phase == .upToDate }

        #expect(updater.ranCommands == [.brewUpgrade(formula: "node")])
        #expect(coordinator.phase == .upToDate)
        #expect(coordinator.runtimeUpdates.isEmpty)
    }
}
