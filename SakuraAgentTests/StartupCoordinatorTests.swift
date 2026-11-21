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
        homebrewInstalled: Bool = true,
        ollamaInstalled: Bool = true,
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
            commandRunner: PythonEnvironmentCommandRunner(processRunner: sympyProcessRunner, locatePython3: { URL(fileURLWithPath: "/usr/bin/python3") })
        )
        let pythonEnvironmentCommandRunner = PythonEnvironmentCommandRunner(
            processRunner: pythonProcessRunner,
            locatePython3: { URL(fileURLWithPath: "/usr/bin/python3") }
        )
        return StartupCoordinator(
            healthChecker: OllamaServiceHealthChecker(modelListing: FakeOllamaModelListing(behavior: health)),
            homebrewLauncher: HomebrewServiceLauncher(commandRunner: commandRunner, isHomebrewInstalled: { homebrewInstalled }),
            commandRunner: commandRunner,
            manifest: manifest,
            searxngService: searxngService,
            modelCatalog: modelCatalog,
            kyoikuKanjiFetcher: kyoikuKanjiFetcher,
            sympyAvailabilityChecker: sympyAvailabilityChecker,
            pythonEnvironmentCommandRunner: pythonEnvironmentCommandRunner,
            updateChecker: UpdateChecker(commandRunner: commandRunner, manifest: manifest, isHomebrewInstalled: { homebrewInstalled }),
            isHomebrewInstalled: { homebrewInstalled },
            isOllamaInstalled: { ollamaInstalled },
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

    @Test func homebrewMissingStopsBeforeAnyOtherCheck() async {
        let coordinator = makeCoordinator(homebrewInstalled: false)

        await coordinator.start()

        #expect(coordinator.phase == .homebrewMissing)
    }

    @Test func ollamaNotInstalledPromptsToInstall() async {
        let coordinator = makeCoordinator(ollamaInstalled: false)

        await coordinator.start()

        #expect(coordinator.phase == .promptInstallOllama)
    }

    @Test func ollamaUnreachablePromptsToStart() async {
        let coordinator = makeCoordinator(health: .fail)

        await coordinator.start()

        #expect(coordinator.phase == .promptStartOllama)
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

    @Test func confirmingInstallRunsBrewInstallThenContinuesTheFlow() async throws {
        let processRunner = FakeProcessRunner()
        let coordinator = makeCoordinator(ollamaInstalled: false, processRunner: processRunner)
        await coordinator.start()
        #expect(coordinator.phase == .promptInstallOllama)

        // The fake always reports installed=false even after "installing",
        // since isOllamaInstalled is a fixed closure here — this exercises
        // the "install finished but still not found" failure path.
        coordinator.userConfirmedInstallOllama()
        await waitUntilPhase(coordinator, equals: .failed(message: "Install finished but Ollama still isn't found"))

        let invocations = processRunner.invocations
        #expect(invocations.first?.arguments == ["install", "ollama"])
        #expect(coordinator.phase == .failed(message: "Install finished but Ollama still isn't found"))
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
        let coordinator = makeCoordinator(ollamaInstalled: false)
        await coordinator.start()
        #expect(coordinator.phase == .promptInstallOllama)

        coordinator.userDeclinedInstallOllama()

        #expect(coordinator.phase == .declinedInstallOllama)
    }

    @Test func decliningStartLeavesAReadableMessageWithRetry() async {
        let coordinator = makeCoordinator(health: .fail)
        await coordinator.start()
        #expect(coordinator.phase == .promptStartOllama)

        coordinator.userDeclinedStartOllama()

        #expect(coordinator.phase == .declinedStartOllama)
    }

    @Test func retryAfterDecliningReRunsTheChecks() async {
        let coordinator = makeCoordinator(health: .fail)
        await coordinator.start()
        coordinator.userDeclinedStartOllama()
        #expect(coordinator.phase == .declinedStartOllama)

        await coordinator.retry()

        #expect(coordinator.phase == .promptStartOllama)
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
        try await Task.sleep(for: .milliseconds(50))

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
        // progressed. A non-zero pacing delay between each of the 4 checks
        // guarantees a minimum elapsed time.
        let coordinator = makeCoordinator(stepPacingDelay: .milliseconds(20))

        let start = Date()
        await coordinator.start()
        let elapsed = Date().timeIntervalSince(start)

        #expect(elapsed >= 0.08) // 4 steps * 20ms, allowing scheduling slack
        #expect(coordinator.phase == .ready)
    }

    @Test func retryResetsTheChecklistAndReRunsChecks() async {
        let coordinator = makeCoordinator(health: .fail)
        await coordinator.start()
        #expect(coordinator.checklist.hasFailure)

        await coordinator.retry()

        #expect(coordinator.phase == .promptStartOllama)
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

    @Test func checkingSympyAvailabilityWhenMissingOffersAnInstallWithoutTouchingPhase() async {
        let coordinator = makeCoordinator(sympyAvailable: false)

        await coordinator.start()
        await coordinator.checkSympyAvailabilityIfNeeded()

        #expect(coordinator.isSympyInstallOffered)
        let step = coordinator.checklist.steps.first { $0.id == "checkSympyAvailability" }
        #expect(step?.state == .succeeded)
        #expect(coordinator.phase == .ready)
    }

    @Test func confirmingInstallSympyRunsThePipInstallAndClearsTheOffer() async throws {
        let processRunner = FakeProcessRunner()
        let coordinator = makeCoordinator(sympyAvailable: false, pythonProcessRunner: processRunner)
        await coordinator.checkSympyAvailabilityIfNeeded()
        #expect(coordinator.isSympyInstallOffered)

        coordinator.userConfirmedInstallSympy()
        // `isSympyInstallInProgress` only flips `true` once the unstructured
        // Task this schedules actually starts running — still `false` in
        // the window right after this call returns — so it can't be the
        // "did it finish" signal. `isSympyInstallOffered` is the one flag
        // that's `true` from the initial offer all the way through install
        // and only clears on the successful completion path.
        await waitUntil { !coordinator.isSympyInstallOffered }

        #expect(processRunner.invocations.first?.arguments == ["-m", "pip", "install", "--user", "sympy"])
        #expect(!coordinator.isSympyInstallOffered)
        #expect(!coordinator.isSympyInstallInProgress)
    }

    @Test func checkForOllamaUpdatesSucceedsItsOwnStepWithoutTouchingPhase() async {
        let coordinator = makeCoordinator(health: .fail)

        await coordinator.checkForOllamaUpdatesIfNeeded()

        let step = coordinator.checklist.steps.first { $0.id == "checkForOllamaUpdates" }
        #expect(step?.state == .succeeded)
        #expect(coordinator.phase == .checking)
    }

    @Test func checkForOllamaUpdatesFailsItsOwnStepWhenHomebrewIsMissing() async {
        let coordinator = makeCoordinator(homebrewInstalled: false)

        await coordinator.checkForOllamaUpdatesIfNeeded()

        let step = coordinator.checklist.steps.first { $0.id == "checkForOllamaUpdates" }
        if case .failed = step?.state {
            // expected
        } else {
            Issue.record("Expected .failed, got \(String(describing: step?.state))")
        }
    }
}
