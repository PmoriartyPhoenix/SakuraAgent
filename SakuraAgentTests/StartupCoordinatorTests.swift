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
        processRunner: FakeProcessRunner = FakeProcessRunner()
    ) -> StartupCoordinator {
        let commandRunner = AllowlistedCommandRunner(
            processRunner: processRunner,
            manifest: manifest,
            locateExecutable: { name in URL(fileURLWithPath: "/opt/homebrew/bin/\(name)") }
        )
        return StartupCoordinator(
            healthChecker: OllamaServiceHealthChecker(modelListing: FakeOllamaModelListing(behavior: health)),
            homebrewLauncher: HomebrewServiceLauncher(commandRunner: commandRunner, isHomebrewInstalled: { homebrewInstalled }),
            commandRunner: commandRunner,
            manifest: manifest,
            isHomebrewInstalled: { homebrewInstalled },
            isOllamaInstalled: { ollamaInstalled },
            hasSufficientDiskSpace: { hasSufficientDiskSpace },
            pollInterval: .milliseconds(1),
            maxPollAttempts: 3
        )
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
        try await Task.sleep(for: .milliseconds(50))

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
        try await Task.sleep(for: .milliseconds(50))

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

    @Test func retryResetsTheChecklistAndReRunsChecks() async {
        let coordinator = makeCoordinator(health: .fail)
        await coordinator.start()
        #expect(coordinator.checklist.hasFailure)

        await coordinator.retry()

        #expect(coordinator.phase == .promptStartOllama)
    }
}
