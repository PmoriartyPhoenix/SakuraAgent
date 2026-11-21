import Testing
import Foundation
@testable import SakuraAgent

@MainActor
struct SearxngPythonSetupTests {
    private func makePaths() -> SearxngPaths {
        SearxngPaths(root: FileManager.default.temporaryDirectory.appendingPathComponent("SearxngPythonSetupTests.\(UUID().uuidString)", isDirectory: true))
    }

    private func makeController(pythonOutput: [String], hasPython: Bool = true, brewURL: URL?, processRunner: FakeProcessRunner? = nil) -> (SearxngServiceController, FakeProcessRunner) {
        let paths = makePaths()
        let runner = processRunner ?? FakeProcessRunner(linesToYield: pythonOutput)
        let commandRunner = SearxngCommandRunner(
            processRunner: runner,
            paths: paths,
            locateSystemPython3: { hasPython ? URL(fileURLWithPath: "/usr/bin/python3") : nil },
            locateBrew: { brewURL }
        )
        return (SearxngServiceController(paths: paths, processRunner: runner, commandRunner: commandRunner), runner)
    }

    @Test func tooOldPythonStopsInstallAndOffersHelpInsteadOfInstallingBehindBack() async {
        let (controller, runner) = makeController(pythonOutput: ["too_old"], brewURL: URL(fileURLWithPath: "/opt/homebrew/bin/brew"))

        await controller.install()

        #expect(controller.pythonSetupNeeded)
        #expect(controller.isHomebrewAvailable)
        guard case .failed(let message) = controller.status else { Issue.record("expected failed"); return }
        #expect(message.contains("Python 3.10"))
        // Only the version check ran — no brew install without being asked.
        #expect(!runner.invocations.contains { $0.arguments.first == "install" })
    }

    @Test func noPythonAtAllAlsoOffersHelp() async {
        let (controller, _) = makeController(pythonOutput: [], hasPython: false, brewURL: nil)

        await controller.install()

        #expect(controller.pythonSetupNeeded)
        #expect(!controller.isHomebrewAvailable)
    }

    @Test func installPythonWithHomebrewRefusesWhenHomebrewIsMissing() async {
        let (controller, runner) = makeController(pythonOutput: [], hasPython: false, brewURL: nil)

        await controller.installPythonWithHomebrewThenInstall()

        #expect(controller.pythonSetupNeeded)
        guard case .failed(let message) = controller.status else { Issue.record("expected failed"); return }
        #expect(message.contains("Homebrew"))
        #expect(runner.invocations.isEmpty)
    }

    @Test func installPythonWithHomebrewRunsBrewThenRechecksPython() async {
        let brewURL = URL(fileURLWithPath: "/opt/homebrew/bin/brew")
        let (controller, runner) = makeController(pythonOutput: ["too_old"], brewURL: brewURL)

        await controller.installPythonWithHomebrewThenInstall()

        #expect(runner.invocations.first == FakeProcessRunner.Invocation(executableURL: brewURL, arguments: ["install", "python@3.13"]))
        // The fake still reports too_old afterwards, so help is offered again.
        #expect(controller.pythonSetupNeeded)
    }

    @Test func helpViewConstantsAreStable() {
        #expect(SearxngPythonHelpView.homebrewCommand == "brew install python@3.13")
        #expect(SearxngPythonHelpView.pythonDownloadURL.host == "www.python.org")
    }

    @Test func commandRunnerReportsHomebrewAvailability() {
        let paths = makePaths()
        let with = SearxngCommandRunner(processRunner: FakeProcessRunner(), paths: paths, locateBrew: { URL(fileURLWithPath: "/x/brew") })
        let without = SearxngCommandRunner(processRunner: FakeProcessRunner(), paths: paths, locateBrew: { nil })
        #expect(with.isHomebrewAvailable)
        #expect(!without.isHomebrewAvailable)
    }
}

@MainActor
struct SearxngPythonAvailabilityRefreshTests {
    @Test func refreshFlagsMissingPythonWithoutInstallingAnything() async {
        let paths = SearxngPaths(root: FileManager.default.temporaryDirectory.appendingPathComponent("SearxngRefresh.\(UUID().uuidString)", isDirectory: true))
        let runner = FakeProcessRunner(linesToYield: ["too_old"])
        let commandRunner = SearxngCommandRunner(processRunner: runner, paths: paths, locateSystemPython3: { URL(fileURLWithPath: "/usr/bin/python3") }, locateBrew: { nil })
        let controller = SearxngServiceController(paths: paths, processRunner: runner, commandRunner: commandRunner)

        let isSuitable = await controller.refreshPythonAvailability()

        #expect(!isSuitable)
        #expect(controller.pythonSetupNeeded)
        #expect(runner.invocations.count == 1)
    }

    @Test func refreshClearsTheFlagWhenPythonIsGoodEnough() async {
        let paths = SearxngPaths(root: FileManager.default.temporaryDirectory.appendingPathComponent("SearxngRefresh.\(UUID().uuidString)", isDirectory: true))
        let runner = FakeProcessRunner(linesToYield: ["ok"])
        let commandRunner = SearxngCommandRunner(processRunner: runner, paths: paths, locateSystemPython3: { URL(fileURLWithPath: "/usr/bin/python3") }, locateBrew: { nil })
        let controller = SearxngServiceController(paths: paths, processRunner: runner, commandRunner: commandRunner)

        #expect(await controller.refreshPythonAvailability())
        #expect(!controller.pythonSetupNeeded)
    }
}

struct SearxngStageProgressTests {
    private let start = Date(timeIntervalSince1970: 1_000)

    @Test func pendingAndFailedShowEmptyDoneShowsFull() {
        #expect(SearxngStageStatus.pending.fraction(at: start, expectedSeconds: 10) == 0)
        #expect(SearxngStageStatus.failed.fraction(at: start, expectedSeconds: 10) == 0)
        #expect(SearxngStageStatus.done.fraction(at: start, expectedSeconds: 10) == 1)
    }

    @Test func measuredProgressWinsAndIsClamped() {
        #expect(SearxngStageStatus.running(startedAt: start, measuredFraction: 0.4).fraction(at: start, expectedSeconds: 10) == 0.4)
        #expect(SearxngStageStatus.running(startedAt: start, measuredFraction: 3).fraction(at: start, expectedSeconds: 10) == 1)
        #expect(SearxngStageStatus.running(startedAt: start, measuredFraction: -1).fraction(at: start, expectedSeconds: 10) == 0)
    }

    @Test func estimatedProgressGrowsButNeverLooksFinished() {
        let running = SearxngStageStatus.running(startedAt: start, measuredFraction: nil)
        #expect(running.fraction(at: start, expectedSeconds: 10) == 0)
        #expect(abs(running.fraction(at: start.addingTimeInterval(5), expectedSeconds: 10) - 0.5) < 0.0001)
        #expect(running.fraction(at: start.addingTimeInterval(500), expectedSeconds: 10) == 0.95)
    }

    @Test func everyStageHasATitleAndPositiveDuration() {
        for stage in SearxngSetupStage.allCases {
            #expect(!stage.title.isEmpty)
            #expect(stage.expectedSeconds > 0)
        }
        #expect(SearxngSetupStage.startStages == [.prepareSettings, .launch, .waitForResponse])
    }
}

@MainActor
struct SearxngControllerStageTests {
    @Test func failedInstallMarksCheckPythonStageFailedAndLeavesTheRestPending() async {
        let paths = SearxngPaths(root: FileManager.default.temporaryDirectory.appendingPathComponent("SearxngStages.\(UUID().uuidString)", isDirectory: true))
        let runner = FakeProcessRunner(linesToYield: ["too_old"])
        let commandRunner = SearxngCommandRunner(processRunner: runner, paths: paths, locateSystemPython3: { URL(fileURLWithPath: "/usr/bin/python3") }, locateBrew: { nil })
        let controller = SearxngServiceController(paths: paths, processRunner: runner, commandRunner: commandRunner)

        await controller.install()

        #expect(controller.activeStages == SearxngSetupStage.allCases)
        #expect(controller.stageStatuses[.checkPython] == .failed)
        #expect(controller.stageStatuses[.downloadSource] == .pending)
        #expect(controller.overallProgress() == 0)
    }

    @Test func startWithoutAVenvLeavesStartStagesListed() async {
        let paths = SearxngPaths(root: FileManager.default.temporaryDirectory.appendingPathComponent("SearxngStages.\(UUID().uuidString)", isDirectory: true))
        let controller = SearxngServiceController(paths: paths, processRunner: FakeProcessRunner())

        await controller.start()

        #expect(controller.activeStages == SearxngSetupStage.startStages)
        #expect(controller.status == .notInstalled)
    }
}

struct RunningStepRingTests {
    @Test func estimateStartsAtZeroGrowsAndNeverLooksFinished() {
        #expect(RunningStepRing.estimatedFraction(elapsed: 0, estimatedSeconds: 8) == 0)
        let early = RunningStepRing.estimatedFraction(elapsed: 2, estimatedSeconds: 8)
        let later = RunningStepRing.estimatedFraction(elapsed: 10, estimatedSeconds: 8)
        #expect(early > 0 && later > early)
        #expect(RunningStepRing.estimatedFraction(elapsed: 10_000, estimatedSeconds: 8) == 0.95)
        #expect(RunningStepRing.estimatedFraction(elapsed: -5, estimatedSeconds: 8) == 0)
    }
}

struct SplashConsoleLinesTests {
    @Test func combinesSourcesWithHeadingsAndSkipsEmptyOnes() {
        #expect(SplashConsoleLines.combine(startup: [], searchEngine: []).isEmpty)
        #expect(SplashConsoleLines.combine(startup: ["a"], searchEngine: []) == ["— Setup —", "a"])
        #expect(SplashConsoleLines.combine(startup: [], searchEngine: ["b"]) == ["— Search engine —", "b"])
        #expect(SplashConsoleLines.combine(startup: ["a"], searchEngine: ["b", "c"]) == ["— Setup —", "a", "— Search engine —", "b", "c"])
    }
}
