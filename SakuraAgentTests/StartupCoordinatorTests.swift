import Testing
import Foundation
@testable import SakuraAgent

@MainActor
struct StartupCoordinatorTests {
    private let manifest = RequiredModelManifest(models: [
        ManifestModelEntry(name: "qwen3:8b", required: true),
        ManifestModelEntry(name: "qwen3:4b", required: false),
    ])

    private func makeCoordinator(
        ollamaRuntime providedRuntime: FakeOllamaRuntime? = nil,
        health: FakeOllamaModelListing.Behavior = .succeed(modelNames: ["qwen3:8b", "qwen3:4b"]),
        hasSufficientDiskSpace: Bool = true,
        processRunner: FakeProcessRunner = FakeProcessRunner(),
        stepPacingDelay: Duration = .zero,
        kyoikuKanjiFetcher: KyoikuKanjiFetcher = KyoikuKanjiFetcher(
            pageFetcher: FakeKyoikuKanjiPageFetcher(behaviorsByURL: [:]),
            cache: KyoikuKanjiCache(defaults: UserDefaults(suiteName: "StartupCoordinatorTests.unused.\(UUID().uuidString)")!)
        ),
        sympyAvailable: Bool = true,
        pythonProcessRunner: FakeProcessRunner = FakeProcessRunner(),
        modelCatalog: ModelCapabilityCatalog = ModelCapabilityCatalog(entries: [
            ModelCapabilityEntry(modelName: "qwen3:8b", strengths: [.general, .code, .vision, .reasoning], isRouterCandidate: true),
        ]),
        enabledConnectors: [ConnectorService] = []
    ) -> StartupCoordinator {
        let ollamaRuntime = providedRuntime ?? FakeOllamaRuntime()
        // Never exercised by these tests (none call `checkSearxngIfNeeded()`
        // or trigger an install/start) — a real `SearxngServiceController`
        // pointed at a throwaway temp directory, with a `FakeProcessRunner`
        // underneath, is enough to satisfy the dependency without touching
        // the real filesystem location or spawning anything.
        let searxngService = SearxngServiceController(
            paths: SearxngPaths(root: FileManager.default.temporaryDirectory.appendingPathComponent("StartupCoordinatorTests.unused.\(UUID().uuidString)", isDirectory: true)),
            processRunner: FakeProcessRunner()
        )
        let commandRunner = AllowlistedCommandRunner(
            processRunner: processRunner,
            manifest: manifest,
            locateExecutable: { name in URL(fileURLWithPath: "/opt/homebrew/bin/\(name)") }
        )
        let sympyProcessRunner = StreamTaggedFakeProcessRunner(
            linesToYield: sympyAvailable ? [] : [ProcessOutputLine(stream: .standardError, text: "ModuleNotFoundError")]
        )
        let sympyAvailabilityChecker = SympyAvailabilityChecker(
            commandRunner: PythonEnvironmentCommandRunner(processRunner: sympyProcessRunner, locatePython3: { URL(fileURLWithPath: "/usr/bin/python3") }, locateVenvPython3: { URL(fileURLWithPath: "/usr/bin/python3") })
        )
        let pythonEnvironmentCommandRunner = PythonEnvironmentCommandRunner(
            processRunner: pythonProcessRunner,
            locatePython3: { URL(fileURLWithPath: "/usr/bin/python3") },
            locateVenvPython3: { URL(fileURLWithPath: "/usr/bin/python3") }
        )
        return StartupCoordinator(
            healthChecker: OllamaServiceHealthChecker(modelListing: FakeOllamaModelListing(behavior: health)),
            ollamaRuntime: ollamaRuntime,
            commandRunner: commandRunner,
            manifest: manifest,
            searxngService: searxngService,
            modelCatalog: modelCatalog,
            kyoikuKanjiFetcher: kyoikuKanjiFetcher,
            sympyAvailabilityChecker: sympyAvailabilityChecker,
            pythonEnvironmentCommandRunner: pythonEnvironmentCommandRunner,
            updateChecker: UpdateChecker(commandRunner: commandRunner, manifest: manifest, isOllamaUpdateAvailable: { await ollamaRuntime.isUpdateAvailable() }),
            hasSufficientDiskSpace: { hasSufficientDiskSpace },
            enabledConnectorServices: { enabledConnectors },
            pollInterval: .milliseconds(1),
            maxPollAttempts: 3,
            stepPacingDelay: stepPacingDelay
        )
    }

    /// `userConfirmedInstallOllama()`/`userConfirmedPullMissingModels()`
    /// schedule unstructured, unawaitable `Task`s (`runningTask` is private
    /// to `StartupCoordinator`) — a fixed `Task.sleep` racing that `Task`'s
    /// MainActor-hop is inherently flaky under scheduler contention (#2026
    /// CI flake). Poll instead of guessing a fixed delay.
    private func waitUntilPhase(
        _ coordinator: StartupCoordinator,
        equals expected: StartupPhase,
        timeoutMilliseconds: Int = 2000
    ) async {
        await waitUntil(timeoutMilliseconds: timeoutMilliseconds) { coordinator.phase == expected }
    }

    /// Same reasoning as `waitUntilPhase`, generalized — other actions on
    /// `StartupCoordinator` (e.g. `userConfirmedInstallSympy()`) land on
    /// booleans other than `phase`.
    private func waitUntil(timeoutMilliseconds: Int = 2000, _ condition: () -> Bool) async {
        let attempts = timeoutMilliseconds / 5
        for _ in 0..<attempts {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    @Test func startupNeverChecksForHomebrew() async {
        let coordinator = makeCoordinator()

        await coordinator.start()

        #expect(!coordinator.checklist.steps.contains { $0.title.localizedCaseInsensitiveContains("homebrew") })
        #expect(coordinator.phase == .ready)
    }

    @Test func ollamaNotInstalledPromptsToInstall() async {
        let coordinator = makeCoordinator(ollamaRuntime: FakeOllamaRuntime(isInstalled: false))

        await coordinator.start()

        #expect(coordinator.phase == .promptInstallOllama)
    }

    @Test func unreachableBuiltInOllamaIsStartedAutomatically() async {
        let runtime = FakeOllamaRuntime()
        let coordinator = makeCoordinator(ollamaRuntime: runtime, health: .fail)

        await coordinator.start()

        #expect(runtime.startCount == 1)
        // The fake server never answers the health check, so startup gives up with a message.
        if case .failed = coordinator.phase {} else { Issue.record("Expected .failed, got \(coordinator.phase)") }
    }

    @Test func unreachableExternalOllamaFailsWithoutStartingAnything() async {
        let runtime = FakeOllamaRuntime(managesServerProcess: false)
        let coordinator = makeCoordinator(ollamaRuntime: runtime, health: .fail)

        await coordinator.start()

        #expect(runtime.startCount == 0)
        if case .failed = coordinator.phase {} else { Issue.record("Expected .failed, got \(coordinator.phase)") }
    }

    @Test func aBuiltInServerThatFailsToStartReportsTheReason() async {
        let runtime = FakeOllamaRuntime()
        runtime.startError = OllamaRuntimeError.serverDidNotBecomeReady
        let coordinator = makeCoordinator(ollamaRuntime: runtime, health: .fail)

        await coordinator.start()

        #expect(coordinator.phase == .failed(message: "Couldn't start Ollama: \(OllamaRuntimeError.serverDidNotBecomeReady.localizedDescription)"))
    }

    @Test func missingRequiredModelPromptsToPull() async {
        let coordinator = makeCoordinator(health: .succeed(modelNames: []))

        await coordinator.start()

        #expect(coordinator.phase == .promptPullMissingModels(["qwen3:8b"]))
    }

    @Test func aMissingModelCategoryRaisesACoverageAlertThatDoesNotBlockReady() async {
        let coordinator = makeCoordinator(modelCatalog: ModelCapabilityCatalog(entries: [
            ModelCapabilityEntry(modelName: "qwen3:8b", strengths: [.general], isRouterCandidate: true),
        ]))
        await coordinator.start()

        #expect(coordinator.phase == .ready)
        #expect(coordinator.missingModelCategories == [.code, .vision, .thinking])
        #expect(coordinator.checklist.hasFailure)
    }

    @Test func anEnabledCloudConnectorCoversMissingCategoriesAndSaysSo() async {
        let coordinator = makeCoordinator(
            modelCatalog: ModelCapabilityCatalog(entries: [
                ModelCapabilityEntry(modelName: "qwen3:8b", strengths: [.general], isRouterCandidate: true),
            ]),
            enabledConnectors: [.anthropic]
        )
        await coordinator.start()

        #expect(coordinator.missingModelCategories.isEmpty)
        #expect(!coordinator.isCoveragePromptVisible)
        #expect(coordinator.categoriesCoveredByCloud.map(\.service) == [.anthropic, .anthropic, .anthropic])
        #expect(coordinator.checklist.steps.contains { $0.title.contains("covered by cloud") })
    }

    @Test func aConnectorWithoutVisionLeavesVisionMissing() async {
        let coordinator = makeCoordinator(
            modelCatalog: ModelCapabilityCatalog(entries: [
                ModelCapabilityEntry(modelName: "qwen3:8b", strengths: [.general], isRouterCandidate: true),
            ]),
            enabledConnectors: [.kimi]
        )
        await coordinator.start()

        #expect(coordinator.missingModelCategories == [.vision])
    }

    @Test func blankOtherFieldFallsBackToTheCategorySuggestion() async {
        let coordinator = makeCoordinator(
            health: .succeed(modelNames: ["qwen3:8b"]),
            modelCatalog: ModelCapabilityCatalog(entries: [
                ModelCapabilityEntry(modelName: "qwen3:8b", strengths: [.general], isRouterCandidate: true),
                ModelCapabilityEntry(modelName: "qwen3:4b", strengths: [.code], isRouterCandidate: false),
            ])
        )
        await coordinator.start()

        #expect(coordinator.suggestedModelName(for: .code) == "qwen3:4b")
        #expect(coordinator.suggestedModelName(for: .vision) == nil)
        #expect(coordinator.modelNameToInstall(typed: "  ", filling: .code) == "qwen3:4b")
        #expect(coordinator.modelNameToInstall(typed: " my-model:7b ", filling: .code) == "my-model:7b")
        #expect(coordinator.modelNameToInstall(typed: "", filling: .vision).isEmpty)
    }

    @Test func uninstalledSearchEngineIsOfferedWithInstallAndNotNow() async {
        let coordinator = makeCoordinator()

        await coordinator.checkSearxngIfNeeded()

        #expect(coordinator.isSearchInstallOffered)
        #expect(coordinator.checklist.steps.first { $0.id == "checkSearxngInstalled" }?.state != .succeeded)

        coordinator.declineSearchInstall()

        #expect(!coordinator.isSearchInstallOffered)
        #expect(coordinator.checklist.steps.first { $0.id == "checkSearxngInstalled" }?.state == .cancelled)
    }

    @Test func dismissingTheSearchRowAlsoHidesThePrompt() async {
        let coordinator = makeCoordinator()
        await coordinator.checkSearxngIfNeeded()

        coordinator.dismissFailedStep("checkSearxngInstalled")

        #expect(!coordinator.isSearchInstallOffered)
    }

    @Test func readyWhenReachableAndAllRequiredModelsPresent() async {
        let coordinator = makeCoordinator(health: .succeed(modelNames: ["qwen3:8b", "qwen3:4b"]))

        await coordinator.start()

        #expect(coordinator.phase == .ready)
        #expect(coordinator.checklist.isComplete)
    }

    @Test func confirmingInstallDownloadsOllamaThenContinuesTheFlow() async throws {
        let runtime = FakeOllamaRuntime(isInstalled: false)
        let coordinator = makeCoordinator(ollamaRuntime: runtime)
        await coordinator.start()
        #expect(coordinator.phase == .promptInstallOllama)

        coordinator.userConfirmedInstallOllama()
        await waitUntilPhase(coordinator, equals: .ready)

        #expect(runtime.installCount == 1)
        #expect(coordinator.phase == .ready)
    }

    @Test func aFailedInstallReportsTheError() async {
        let runtime = FakeOllamaRuntime(isInstalled: false)
        runtime.installError = EmbeddedOllamaInstallError.checksumMismatch
        let coordinator = makeCoordinator(ollamaRuntime: runtime)
        await coordinator.start()

        coordinator.userConfirmedInstallOllama()
        await waitUntil { if case .failed = coordinator.phase { return true } else { return false } }

        if case .failed = coordinator.phase {} else { Issue.record("Expected .failed, got \(coordinator.phase)") }
    }

    @Test func confirmingPullMissingModelsRunsOllamaPullAndReachesReady() async throws {
        let processRunner = FakeProcessRunner()
        let coordinator = makeCoordinator(health: .succeed(modelNames: []), processRunner: processRunner)
        await coordinator.start()
        #expect(coordinator.phase == .promptPullMissingModels(["qwen3:8b"]))

        coordinator.userConfirmedPullMissingModels()
        await waitUntilPhase(coordinator, equals: .ready)

        let invocations = processRunner.invocations
        #expect(invocations.first?.arguments == ["pull", "qwen3:8b"])
        #expect(coordinator.phase == .ready)
    }

    @Test func cancellingAnInFlightPullLeavesTheStepCancelled() async throws {
        let processRunner = FakeProcessRunner(hangsUntilCancelled: true)
        let coordinator = makeCoordinator(health: .succeed(modelNames: []), processRunner: processRunner)
        await coordinator.start()
        #expect(coordinator.phase == .promptPullMissingModels(["qwen3:8b"]))

        coordinator.userConfirmedPullMissingModels()
        try await Task.sleep(for: .milliseconds(20))
        #expect(coordinator.phase == .pullingModels)

        coordinator.cancelCurrentAction()
        try await Task.sleep(for: .milliseconds(50))

        #expect(coordinator.phase == .cancelled)
    }

    @Test func decliningInstallLeavesAReadableMessageWithRetry() async {
        let coordinator = makeCoordinator(ollamaRuntime: FakeOllamaRuntime(isInstalled: false))
        await coordinator.start()
        #expect(coordinator.phase == .promptInstallOllama)

        coordinator.userDeclinedInstallOllama()

        #expect(coordinator.phase == .declinedInstallOllama)
    }

    @Test func readyOffersMissingOptionalModelsWithoutBlocking() async {
        let coordinator = makeCoordinator(health: .succeed(modelNames: ["qwen3:8b"]))

        await coordinator.start()

        #expect(coordinator.phase == .ready)
        #expect(coordinator.optionalModelNamesAvailable == ["qwen3:4b"])
    }

    @Test func pullingAnOptionalModelStaysReadyAndRemovesItFromTheOffer() async throws {
        let processRunner = FakeProcessRunner()
        let coordinator = makeCoordinator(health: .succeed(modelNames: ["qwen3:8b"]), processRunner: processRunner)
        await coordinator.start()
        #expect(coordinator.optionalModelNamesAvailable == ["qwen3:4b"])

        coordinator.userConfirmedPullOptionalModel("qwen3:4b")
        // Wait for the pull to finish rather than a fixed sleep, which is too short on a loaded machine.
        for _ in 0..<400 where coordinator.optionalModelPullInProgress != nil || !coordinator.optionalModelNamesAvailable.isEmpty {
            try await Task.sleep(for: .milliseconds(5))
        }

        #expect(processRunner.invocations.first?.arguments == ["pull", "qwen3:4b"])
        #expect(coordinator.phase == .ready)
        #expect(coordinator.optionalModelNamesAvailable.isEmpty)
        #expect(coordinator.optionalModelPullInProgress == nil)
    }

    @Test func insufficientDiskSpaceFailsBeforePullingARequiredModel() async throws {
        let processRunner = FakeProcessRunner()
        let coordinator = makeCoordinator(
            health: .succeed(modelNames: []),
            hasSufficientDiskSpace: false,
            processRunner: processRunner
        )
        await coordinator.start()
        #expect(coordinator.phase == .promptPullMissingModels(["qwen3:8b"]))

        coordinator.userConfirmedPullMissingModels()
        try await Task.sleep(for: .milliseconds(50))

        #expect(processRunner.invocations.isEmpty)
        if case .failed(let message) = coordinator.phase {
            #expect(message.contains("disk space"))
        } else {
            Issue.record("Expected .failed, got \(coordinator.phase)")
        }
    }

    @Test func insufficientDiskSpaceFailsBeforePullingAnOptionalModel() async throws {
        let processRunner = FakeProcessRunner()
        let coordinator = makeCoordinator(
            health: .succeed(modelNames: ["qwen3:8b"]),
            hasSufficientDiskSpace: false,
            processRunner: processRunner
        )
        await coordinator.start()
        #expect(coordinator.optionalModelNamesAvailable == ["qwen3:4b"])

        coordinator.userConfirmedPullOptionalModel("qwen3:4b")
        try await Task.sleep(for: .milliseconds(50))

        #expect(processRunner.invocations.isEmpty)
        #expect(coordinator.optionalModelNamesAvailable == ["qwen3:4b"])
        if case .failed(let message) = coordinator.phase {
            #expect(message.contains("disk space"))
        } else {
            Issue.record("Expected .failed, got \(coordinator.phase)")
        }
    }

    @Test func stepPacingDelayHoldsEachStepVisibleBeforeItResolves() async {
        // Regression test for a real report: on a machine where every check
        // passes instantly, `.checking` -> `.ready` could resolve inside a
        // single SwiftUI frame, so the splash's checklist never visibly
        // progressed. A non-zero pacing delay between each of the 3 checks
        // guarantees a minimum elapsed time.
        let coordinator = makeCoordinator(stepPacingDelay: .milliseconds(20))

        let start = Date()
        await coordinator.start()
        let elapsed = Date().timeIntervalSince(start)

        #expect(elapsed >= 0.05) // 3 steps * 20ms = 60ms, allowing scheduling slack
        #expect(coordinator.phase == .ready)
    }

    @Test func retryResetsTheChecklistAndReRunsChecks() async {
        let coordinator = makeCoordinator(health: .fail)
        await coordinator.start()
        #expect(coordinator.checklist.hasFailure)

        await coordinator.retry()

        if case .failed = coordinator.phase {} else { Issue.record("Expected .failed, got \(coordinator.phase)") }
    }

    @Test func fetchingKanjiGradeDataAppendsAndSucceedsItsOwnStepWithoutTouchingPhase() async {
        let fetcher = KyoikuKanjiFetcher(
            pageFetcher: FakeKyoikuKanjiPageFetcher(behaviorsByURL: [
                KyoikuKanjiFetcher.mextURL: .succeed(page: KyoikuKanjiFixtures.validPage),
            ]),
            cache: KyoikuKanjiCache(defaults: UserDefaults(suiteName: "StartupCoordinatorTests.\(UUID().uuidString)")!)
        )
        let coordinator = makeCoordinator(kyoikuKanjiFetcher: fetcher)
        #expect(coordinator.checklist.steps.map(\.id).contains("fetchKanjiGradeData") == false)

        await coordinator.fetchKanjiGradeDataIfNeeded()

        let step = coordinator.checklist.steps.first { $0.id == "fetchKanjiGradeData" }
        #expect(step?.state == .succeeded)
        #expect(coordinator.phase == .checking)
    }

    @Test func fetchingKanjiGradeDataFailsItsOwnStepWithoutTouchingPhaseWhenBothSourcesFail() async {
        let fetcher = KyoikuKanjiFetcher(
            pageFetcher: FakeKyoikuKanjiPageFetcher(behaviorsByURL: [:]),
            cache: KyoikuKanjiCache(defaults: UserDefaults(suiteName: "StartupCoordinatorTests.\(UUID().uuidString)")!)
        )
        let coordinator = makeCoordinator(kyoikuKanjiFetcher: fetcher)

        await coordinator.start()
        await coordinator.fetchKanjiGradeDataIfNeeded()

        let step = coordinator.checklist.steps.first { $0.id == "fetchKanjiGradeData" }
        if case .failed = step?.state {
            // expected
        } else {
            Issue.record("Expected .failed, got \(String(describing: step?.state))")
        }
        #expect(coordinator.phase == .ready)
    }

    @Test func checkingSympyAvailabilityWhenAvailableDoesNotOfferAnInstall() async {
        let coordinator = makeCoordinator(sympyAvailable: true)

        await coordinator.checkSympyAvailabilityIfNeeded()

        #expect(coordinator.hasCheckedSympyAvailability)
        #expect(!coordinator.isSympyInstallOffered)
        let step = coordinator.checklist.steps.first { $0.id == "checkSympyAvailability" }
        #expect(step?.state == .succeeded)
        #expect(coordinator.phase == .checking)
    }

    /// SymPy lives in the app's own venv, so a missing install is fixed
    /// without asking — never surfaced as an Install offer.
    @Test func missingSympyIsInstalledAutomaticallyWithoutAnOffer() async {
        let processRunner = FakeProcessRunner()
        let coordinator = makeCoordinator(sympyAvailable: false, pythonProcessRunner: processRunner)

        await coordinator.start()
        await coordinator.checkSympyAvailabilityIfNeeded()

        #expect(processRunner.invocations.first?.arguments == ["-m", "pip", "install", "sympy"])
        #expect(!coordinator.isSympyInstallOffered)
        #expect(!coordinator.isSympyInstallInProgress)
        #expect(coordinator.hasCheckedSympyAvailability)
        #expect(coordinator.checklist.steps.first { $0.id == "checkSympyAvailability" }?.state == .succeeded)
        #expect(coordinator.checklist.steps.first { $0.id == "installSympy" }?.state == .succeeded)
        #expect(coordinator.phase == .ready)
    }

    @Test func checkForOllamaUpdatesSucceedsItsOwnStepWithoutTouchingPhase() async {
        let coordinator = makeCoordinator(health: .fail)

        await coordinator.checkForOllamaUpdatesIfNeeded()

        let step = coordinator.checklist.steps.first { $0.id == "checkForOllamaUpdates" }
        #expect(step?.state == .succeeded)
        #expect(coordinator.phase == .checking)
    }

    @Test func ollamaServerUpdatesAreOfferedAndAppliedWithoutHomebrew() async {
        let runtime = FakeOllamaRuntime()
        runtime.updateAvailable = true
        let coordinator = makeCoordinator(ollamaRuntime: runtime)

        await coordinator.checkForOllamaUpdatesIfNeeded()
        #expect(coordinator.isOllamaUpgradeAvailable)
        #expect(coordinator.upgradeOfferSummary.contains("Ollama"))

        coordinator.userConfirmedUpgrade()
        await waitUntil { !coordinator.isOllamaUpgradeAvailable && !coordinator.isUpgradeInProgress }

        #expect(runtime.updateCount == 1)
        #expect(!coordinator.isOllamaUpgradeAvailable)
    }

}
