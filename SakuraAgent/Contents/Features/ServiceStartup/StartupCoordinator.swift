import Foundation
import Observation

/// Where the startup flow currently stands. Drives which prompt/button the
/// splash screen shows.
enum StartupPhase: Equatable {
    case checking
    case promptInstallOllama
    case declinedInstallOllama
    case installingOllama
    case startingOllama
    case promptPullMissingModels([String])
    case pullingModels
    case ready
    case cancelled
    case failed(message: String)
}

private enum StartupStepID {
    static let checkOllamaInstalled = "checkOllamaInstalled"
    static let checkOllamaRunning = "checkOllamaRunning"
    static let checkRequiredModels = "checkRequiredModels"
    static let fetchKanjiGradeData = "fetchKanjiGradeData"
    static let fetchDictionaryData = "fetchDictionaryData"
    static let updateDictionaryData = "updateDictionaryData"
    static let checkSympyAvailability = "checkSympyAvailability"
    static let checkForOllamaUpdates = "checkForOllamaUpdates"
    static let installSympy = "installSympy"
    static let checkMathSteps = "checkMathSteps"
    static let installMathSteps = "installMathSteps"
    static let upgradeDependencies = "upgradeDependencies"
    static let checkSearxngInstalled = "checkSearxngInstalled"
    static let startSearxng = "startSearxng"
    static let checkModelCoverage = "checkModelCoverage"
    static let maintainUserPreferenceMemory = "maintainUserPreferenceMemory"
    static func pullModel(_ name: String) -> String { "pullModel.\(name)" }
}

/// Where the startup screen puts each row when it lists the checklist in two
/// columns: quick checks first, the slow ones (downloads, installs, update
/// and memory checks) at the bottom of their column, and the update check last
/// of all — the bottom of the right-hand column.
nonisolated enum StartupChecklistLayout {
    static let longRunningStepIDs: Set<String> = [
        "fetchKanjiGradeData", "fetchDictionaryData", "updateDictionaryData", "installSympy", "installMathSteps",
        "upgradeDependencies", "checkSearxngInstalled", "startSearxng", "maintainUserPreferenceMemory",
    ]
    static let lastStepID = "checkForOllamaUpdates"
}

/// Drives the Phase 1 startup flow end to end: Ollama installed, Ollama
/// running, required models present — prompting before any fix-it action and
/// polling after starting the service, per the plan's "Startup flow" and
/// "Error states" sections. Ollama is the app's own built-in copy (or the
/// user's external server), so no package manager is involved. `SplashScreenView` renders
/// `phase`, `checklist`, and `consoleLines`; it never talks to `ProcessRunner`
/// or `OllamaServiceHealthChecker` directly.
///
/// All user-facing text here is wrapped in `String(localized:)` so it goes
/// through the String Catalog (Phase 3) instead of staying hardcoded
/// English, per Phase 1's "bilingual strings await Phase 3" deferral.
@MainActor
@Observable
final class StartupCoordinator {
    private(set) var phase: StartupPhase = .checking
    let checklist: InstallStepChecklist
    /// Live output from whatever allowlisted command is currently running,
    /// for the install console pane. Cleared at the start of each action.
    private(set) var consoleLines: [String] = []
    /// Real download progress (0...1) for the checklist rows that are
    /// downloading right now, keyed by step ID.
    private(set) var stepProgress: [String: Double] = [:]
    /// The most recent download progress, for the bar at the bottom of the window.
    private(set) var currentDownloadFraction: Double?
    /// Optional models not currently installed, offered once `phase` reaches
    /// `.ready` (plan: "optional models are offered but never block
    /// startup"). Pulling one (`userConfirmedPullOptionalModel`) doesn't
    /// change `phase` away from `.ready`.
    private(set) var optionalModelNamesAvailable: [String] = []
    /// Set while an optional-model pull is running, keyed by model name, so
    /// the UI can show per-model progress without a phase change.
    private(set) var optionalModelPullInProgress: String?
    /// `true` once the non-blocking startup check finds `sympy` missing —
    /// offered on the ready screen the same way optional models are,
    /// never blocking `phase`.
    private(set) var isSympyInstallOffered = false
    private(set) var isSympyInstallInProgress = false
    /// `false` until `checkSympyAvailabilityIfNeeded()` resolves — lets
    /// `SplashScreenView` tell "not checked yet" apart from "checked, not
    /// needed," since both otherwise look like `isSympyInstallOffered ==
    /// false`. Needed because this check runs concurrently with `start()`
    /// and isn't guaranteed to finish before `phase` reaches `.ready`.
    private(set) var hasCheckedSympyAvailability = false
    /// Step-by-step algebra (mathsteps on Node), same offer-don't-force
    /// shape as sympy: set by `checkMathStepsAvailabilityIfNeeded()`.
    private(set) var isMathStepsInstallOffered = false
    private(set) var isMathStepsInstallInProgress = false
    private(set) var hasCheckedMathStepsAvailability = false
    /// Set by `checkForOllamaUpdatesIfNeeded()`: Ollama and the runtime
    /// dependencies (Node, Python, SymPy, mathsteps) with a newer version.
    /// Offered on the ready screen with an Upgrade button; nothing upgrades
    /// until it is pressed.
    private(set) var isOllamaUpgradeAvailable = false
    /// Installed models with a newer version in the registry (verified by
    /// digest, not "might have changed").
    private(set) var outdatedModelNames: [String] = []
    private(set) var runtimeUpdatesAvailable: [RuntimeComponentUpdate] = []
    private(set) var isUpgradeInProgress = false
    /// `false` until the launch update check finishes (or fails), so the
    /// splash can wait for it before treating "nothing offered yet" as "nothing to upgrade".
    private(set) var hasFinishedUpdateCheck = false
    /// Everything the Upgrade button would upgrade — informational runtime
    /// entries (no `upgrade` action) are listed by Settings, not offered here.
    var upgradeOfferSummary: [String] {
        (isOllamaUpgradeAvailable ? ["Ollama"] : [])
            + runtimeUpdatesAvailable.filter { $0.upgrade != nil }.map(\.title)
            + outdatedModelNames
    }
    var isUpgradeOffered: Bool { !upgradeOfferSummary.isEmpty }
    /// `true` when Node is missing or too old, so the UI offers "Install Node
    /// with Homebrew" (or instructions without Homebrew) instead of a plain Install.
    private(set) var mathStepsNeedsNode = false
    var isHomebrewAvailableForNode: Bool { nodeCommandRunner.isHomebrewAvailable }
    /// `false` until `checkSearxngIfNeeded()` resolves — same reasoning as
    /// `hasCheckedSympyAvailability`: that check runs concurrently with
    /// `start()` and isn't guaranteed to finish before `phase` reaches
    /// `.ready`, and unlike sympy, an uninstalled search engine *does* fail
    /// its own checklist row (so `attemptAutoAdvance` blocks on it via the
    /// generic `hasFailure` check) — but only once this flag confirms the
    /// row actually exists and was checked, not just that it hasn't failed
    /// yet because it hasn't run.
    private(set) var hasCheckedSearxngInstallation = false
    /// Categories (code / vision / general / thinking) with no installed
    /// model — set by `evaluateModelCoverage`, shown as a failed
    /// "Check model coverage" row whose Retry downloads the recommendations.
    private(set) var missingModelCategories: [ModelCategory] = []
    /// Manifest models that would fill the missing categories, shown in the
    /// install prompt and pulled by `installRecommendedCoverageModels()`.
    private(set) var recommendedCoverageModelNames: [String] = []
    private(set) var isInstallingCoverageModels = false
    /// Categories with no local model that an enabled cloud connector covers.
    private(set) var categoriesCoveredByCloud: [(category: ModelCategory, service: ConnectorService)] = []
    private var hasDeclinedCoveragePrompt = false

    /// `true` while the "missing model" prompt should be on screen: a
    /// category is uncovered, startup has otherwise finished, and the user
    /// hasn't said "not now".
    var isCoveragePromptVisible: Bool {
        phase == .ready && !missingModelCategories.isEmpty && !hasDeclinedCoveragePrompt
    }

    private let searxngService: SearxngServiceController
    private var modelCatalog: ModelCapabilityCatalog
    private let healthChecker: OllamaServiceHealthChecker
    private let ollamaRuntime: any OllamaRuntimeManaging
    private let commandRunner: AllowlistedCommandRunner
    private let manifest: RequiredModelManifest
    private let kyoikuKanjiFetcher: KyoikuKanjiFetcher
    private let dictionaryUpdateCoordinator: DictionaryUpdateCoordinator
    private let sympyAvailabilityChecker: SympyAvailabilityChecker
    private let pythonEnvironmentCommandRunner: PythonEnvironmentCommandRunner
    private let mathStepsAvailabilityChecker: MathStepsAvailabilityChecker
    private let runtimeUpdater: (any RuntimeDependencyUpdating)?
    private let nodeCommandRunner: NodeCommandRunner
    private let updateChecker: UpdateChecker
    private let userPreferenceMemoryMaintainer: UserPreferenceMemoryMaintainer
    private let enabledConnectorServices: @Sendable () -> [ConnectorService]
    private let hasSufficientDiskSpace: @Sendable () -> Bool
    private let pollInterval: Duration
    private let maxPollAttempts: Int
    /// Held between a checklist step starting and resolving so each step is
    /// actually perceptible on a machine where every check passes instantly
    /// — without this, `.checking` → `.ready` can resolve inside a single
    /// SwiftUI frame and the splash screen's checklist never visibly
    /// progresses (reported directly: the user never saw it "checking"
    /// anything). Zero in tests via the initializer default below being
    /// overridden, so this never slows down the test suite.
    private let stepPacingDelay: Duration

    /// The in-flight install/start/pull action, if any. Cancelling it causes
    /// the consuming `for await` loop to stop, which tears down the
    /// `AsyncStream` and (via `FoundationProcessRunner`'s `onTermination`)
    /// politely terminates the underlying process — the plan's Cancel button.
    private var runningTask: Task<Void, Never>?

    init(
        healthChecker: OllamaServiceHealthChecker,
        ollamaRuntime: any OllamaRuntimeManaging,
        commandRunner: AllowlistedCommandRunner,
        manifest: RequiredModelManifest,
        searxngService: SearxngServiceController,
        modelCatalog: ModelCapabilityCatalog = (try? ModelCapabilityCatalogLoader.load()) ?? ModelCapabilityCatalog(entries: []),
        kyoikuKanjiFetcher: KyoikuKanjiFetcher = KyoikuKanjiFetcher(),
        dictionaryUpdateCoordinator: DictionaryUpdateCoordinator = DictionaryUpdateCoordinator(),
        sympyAvailabilityChecker: SympyAvailabilityChecker = SympyAvailabilityChecker(),
        pythonEnvironmentCommandRunner: PythonEnvironmentCommandRunner = PythonEnvironmentCommandRunner(processRunner: FoundationProcessRunner()),
        nodeCommandRunner: NodeCommandRunner = NodeCommandRunner(processRunner: FoundationProcessRunner()),
        mathStepsAvailabilityChecker: MathStepsAvailabilityChecker? = nil,
        runtimeUpdater: (any RuntimeDependencyUpdating)? = nil,
        updateChecker: UpdateChecker? = nil,
        userPreferenceMemoryMaintainer: UserPreferenceMemoryMaintainer = UserPreferenceMemoryMaintainer(store: UserPreferenceMemoryStore()),
        hasSufficientDiskSpace: @escaping @Sendable () -> Bool = { DiskSpaceChecker.hasSufficientSpaceForModelPull() },
        enabledConnectorServices: @escaping @Sendable () -> [ConnectorService] = { ConnectorAvailability().enabledReadyCloudServices() },
        pollInterval: Duration = .seconds(1),
        maxPollAttempts: Int = 15,
        stepPacingDelay: Duration = .milliseconds(350)
    ) {
        self.healthChecker = healthChecker
        self.ollamaRuntime = ollamaRuntime
        self.commandRunner = commandRunner
        self.manifest = manifest
        self.searxngService = searxngService
        self.modelCatalog = modelCatalog
        self.kyoikuKanjiFetcher = kyoikuKanjiFetcher
        self.dictionaryUpdateCoordinator = dictionaryUpdateCoordinator
        self.sympyAvailabilityChecker = sympyAvailabilityChecker
        self.pythonEnvironmentCommandRunner = pythonEnvironmentCommandRunner
        self.nodeCommandRunner = nodeCommandRunner
        self.runtimeUpdater = runtimeUpdater
        self.mathStepsAvailabilityChecker = mathStepsAvailabilityChecker ?? MathStepsAvailabilityChecker(commandRunner: nodeCommandRunner)
        self.updateChecker = updateChecker ?? UpdateChecker(commandRunner: commandRunner, manifest: manifest, isOllamaUpdateAvailable: { await ollamaRuntime.isUpdateAvailable() })
        self.userPreferenceMemoryMaintainer = userPreferenceMemoryMaintainer
        self.hasSufficientDiskSpace = hasSufficientDiskSpace
        self.enabledConnectorServices = enabledConnectorServices
        self.pollInterval = pollInterval
        self.maxPollAttempts = maxPollAttempts
        self.stepPacingDelay = stepPacingDelay

        self.checklist = InstallStepChecklist(steps: [
            InstallStep(id: StartupStepID.checkOllamaInstalled, title: appString("Check Ollama is installed")),
            InstallStep(id: StartupStepID.checkOllamaRunning, title: appString("Check Ollama is running")),
            InstallStep(id: StartupStepID.checkRequiredModels, title: appString("Check required models")),
        ])
    }

    /// Runs the read-only checks (no install/start actions) and sets `phase`
    /// to whatever the user needs to confirm next, or `.ready`.
    func start() async {
        // An Xcode preview only draws views; it must not start Ollama, search, node or python.
        guard !ChildProcessEnvironment.isRunningForXcodePreviews else { return }
        phase = .checking

        checklist.start(StartupStepID.checkOllamaInstalled)
        await pace()
        guard ollamaRuntime.isInstalled else {
            checklist.fail(StartupStepID.checkOllamaInstalled, message: appString("Ollama is not installed"))
            phase = .promptInstallOllama
            return
        }
        checklist.succeed(StartupStepID.checkOllamaInstalled)

        await checkOllamaRunningThenModels()
    }

    /// Held between a checklist step starting and resolving — see
    /// `stepPacingDelay`'s doc comment for why this exists.
    private func pace() async {
        try? await Task.sleep(for: stepPacingDelay)
    }

    /// Stops whatever install/start/pull action is in flight. The checklist
    /// step it was running is left in a "cancelled" state with a Retry path
    /// via `retry()`.
    func cancelCurrentAction() {
        runningTask?.cancel()
    }

    func userConfirmedInstallOllama() {
        runningTask = Task { [weak self] in await self?.performInstallOllama() }
    }

    /// The plan's "user declines" error state: stops at a readable message
    /// with a Retry path, rather than silently doing nothing.
    func userDeclinedInstallOllama() {
        phase = .declinedInstallOllama
    }

    func userConfirmedPullMissingModels() {
        runningTask = Task { [weak self] in await self?.performPullMissingModels() }
    }

    /// Pulls one optional model without leaving `.ready` or blocking startup.
    func userConfirmedPullOptionalModel(_ modelName: String) {
        guard phase == .ready, optionalModelPullInProgress == nil else { return }
        runningTask = Task { [weak self] in await self?.performPullOptionalModel(modelName) }
    }

    /// Fetches and caches the real kyōiku-kanji-by-grade reference data so
    /// `KanjiGradeLevel.systemPromptInstruction` can restrict Japanese
    /// replies to a literal character list. Appended as its own row in the
    /// splash checklist (same dynamic-append pattern as the "Pull <model>"
    /// rows) rather than part of the initial steps, so `isComplete` keeps
    /// meaning "the blocking startup checks finished" for callers that only
    /// ever run `start()`. Deliberately never touches `phase` — the plan
    /// calls for this to be "not required to pass startup," so a slow or
    /// failed fetch can never block the app from becoming ready.
    func fetchKanjiGradeDataIfNeeded() async {
        checklist.appendStep(id: StartupStepID.fetchKanjiGradeData, title: appString("Fetch kanji grade-level data"))
        checklist.start(StartupStepID.fetchKanjiGradeData)
        if await kyoikuKanjiFetcher.fetchAndCacheIfNeeded() {
            checklist.succeed(StartupStepID.fetchKanjiGradeData)
        } else {
            checklist.fail(StartupStepID.fetchKanjiGradeData, message: appString("Couldn't fetch kanji grade-level data"))
        }
    }

    /// Fetches and indexes JMdict (and any opt-in EDRDG dataset the user
    /// already enabled) — the same "not required to pass startup" shape as
    /// `fetchKanjiGradeDataIfNeeded()` above, kicked off alongside it rather
    /// than as a separate startup concept. `DictionaryUpdateCoordinator`
    /// itself never throws, so there's no failure state to show here beyond
    /// the checklist row simply not appearing to succeed.
    func fetchDictionaryDataIfNeeded() async {
        // Step 1: load what is already on disk, so lookups work right away.
        checklist.appendStep(id: StartupStepID.fetchDictionaryData, title: appString("Load dictionaries"))
        checklist.start(StartupStepID.fetchDictionaryData)
        dictionaryUpdateCoordinator.loadEnabledFromDiskCache()
        checklist.succeed(StartupStepID.fetchDictionaryData)

        // Step 2, its own row: download newer data for any dictionary that is due.
        // Never fails the row — offline just keeps the loaded copy.
        checklist.appendStep(id: StartupStepID.updateDictionaryData, title: appString("Update dictionaries"))
        checklist.start(StartupStepID.updateDictionaryData)
        await dictionaryUpdateCoordinator.updateDueDatasets()
        checklist.succeed(StartupStepID.updateDictionaryData)
    }

    /// Checks whether `sympy` is importable by the system's `python3` —
    /// Ensemble's equation-solving path needs it, pure arithmetic doesn't.
    /// Same dynamic-append, never-touches-`phase` pattern as
    /// `fetchKanjiGradeDataIfNeeded()`, and independent of whether Ensemble
    /// itself is toggled on in Settings. Always succeeds its own checklist
    /// row — missing `sympy` isn't an error, it's an optional offer
    /// surfaced separately via `isSympyInstallOffered`, the same way
    /// `optionalModelNamesAvailable` surfaces optional models without
    /// failing "Check required models."
    func checkSympyAvailabilityIfNeeded() async {
        checklist.appendStep(id: StartupStepID.checkSympyAvailability, title: appString("Check equation-solving tools"))
        checklist.start(StartupStepID.checkSympyAvailability)
        // First run: create the app's own Python venv so nothing is ever
        // installed into a system Python. A failure here (no python3) just
        // leaves sympy unavailable; the install offer surfaces the error.
        try? await createPythonEnvironmentIfNeeded()
        let isAvailable = await sympyAvailabilityChecker.isSympyAvailable()
        checklist.succeed(StartupStepID.checkSympyAvailability)
        if !isAvailable {
            // SymPy lives only in the app's own venv, so it's installed
            // without asking. A failure shows on its own checklist row
            // (with Retry) rather than as an install offer.
            isSympyInstallOffered = true
            await performInstallSympy()
        }
        hasCheckedSympyAvailability = true
    }

    /// Checks Node and the mathsteps package. Like sympy, never an error:
    /// missing tools are an optional offer (`isMathStepsInstallOffered`), and
    /// the app still solves math without the intermediate steps.
    func checkMathStepsAvailabilityIfNeeded() async {
        checklist.appendStep(id: StartupStepID.checkMathSteps, title: appString("Check step-by-step algebra tools"))
        checklist.start(StartupStepID.checkMathSteps)
        let availability = await mathStepsAvailabilityChecker.availability()
        mathStepsNeedsNode = availability == .nodeMissing || availability == .nodeTooOld
        // Only Node itself (a system tool) is ever offered. The mathsteps
        // package lives in the app's own folder, so it's installed without asking.
        isMathStepsInstallOffered = mathStepsNeedsNode
        checklist.succeed(StartupStepID.checkMathSteps)
        if availability == .packageNotInstalled {
            await performInstallMathSteps()
        }
        hasCheckedMathStepsAvailability = true
    }

    /// The offer's Install button: installs mathsteps into the app's own
    /// folder (never globally), only after the user pressed it.
    func userConfirmedInstallMathSteps() {
        guard isMathStepsInstallOffered, !mathStepsNeedsNode, !isMathStepsInstallInProgress else { return }
        runningTask = Task { [weak self] in await self?.performInstallMathSteps() }
    }

    /// The "Install Node with Homebrew" button: installs Node, then mathsteps.
    func userConfirmedInstallNodeWithHomebrew() {
        guard isMathStepsInstallOffered, mathStepsNeedsNode, !isMathStepsInstallInProgress else { return }
        runningTask = Task { [weak self] in await self?.performInstallMathSteps(installingNodeWithHomebrew: true) }
    }

    private func performInstallMathSteps(installingNodeWithHomebrew: Bool = false) async {
        isMathStepsInstallInProgress = true
        consoleLines = []
        checklist.appendStep(id: StartupStepID.installMathSteps, title: appString("Install step-by-step algebra tools"))
        checklist.start(StartupStepID.installMathSteps)
        do {
            if installingNodeWithHomebrew {
                for await line in try nodeCommandRunner.run(.installHomebrewNode) {
                    try Task.checkCancellation()
                    consoleLines.append(line.text)
                }
            }
            for await line in try nodeCommandRunner.run(.installMathsteps) {
                try Task.checkCancellation()
                consoleLines.append(line.text)
            }
            try Task.checkCancellation()
            // Re-check rather than trust the exit: npm failures only show on stderr.
            let availability = await mathStepsAvailabilityChecker.availability()
            if availability == .ready {
                checklist.succeed(StartupStepID.installMathSteps)
                isMathStepsInstallOffered = false
                mathStepsNeedsNode = false
            } else {
                mathStepsNeedsNode = availability == .nodeMissing || availability == .nodeTooOld
                isMathStepsInstallOffered = mathStepsNeedsNode
                checklist.fail(StartupStepID.installMathSteps, message: appString("The tools didn't finish installing"))
            }
        } catch is CancellationError {
            checklist.cancel(StartupStepID.installMathSteps)
        } catch {
            checklist.fail(StartupStepID.installMathSteps, message: "\(error)")
        }
        isMathStepsInstallInProgress = false
    }

    /// Installs `sympy` for the system's `python3` — only ever run after
    /// explicit user confirmation (the ready screen's offer), never
    /// automatically. Doesn't touch `phase`.
    func userConfirmedInstallSympy() {
        guard isSympyInstallOffered, !isSympyInstallInProgress else { return }
        runningTask = Task { [weak self] in await self?.performInstallSympy() }
    }

    /// Checks whether the app's private SearXNG instance is installed and,
    /// if so, starts it — same dynamic-append pattern as
    /// `fetchKanjiGradeDataIfNeeded()`, except an uninstalled instance
    /// genuinely fails its own row (rather than just setting an "offered"
    /// flag), so the existing `InstallStepChecklistView` Retry/Dismiss
    /// affordance doubles as the install prompt: Retry installs it, Dismiss
    /// skips it for this session and lets the rest of startup proceed with
    /// search unavailable.
    func checkSearxngIfNeeded() async {
        checklist.appendStep(id: StartupStepID.checkSearxngInstalled, title: appString("Check search engine is installed"))
        checklist.appendStep(id: StartupStepID.startSearxng, title: appString("Start search engine"))
        checklist.start(StartupStepID.checkSearxngInstalled)
        if await searxngService.isInstalled() {
            checklist.succeed(StartupStepID.checkSearxngInstalled)
            await startSearxngAndUpdateChecklist()
        } else {
            // Not installed: also look for Python now, so the help (Homebrew
            // install / how to get Python) shows immediately if it's missing.
            let hasPython = await searxngService.refreshPythonAvailability()
            if hasPython {
                // The engine lives in the app's own folder and venv, so it's
                // installed without asking. Only a missing Python is offered.
                await performInstallSearxng()
            } else {
                isSearchInstallOffered = true
                checklist.fail(
                    StartupStepID.checkSearxngInstalled,
                    message: appString("Not installed — needs Python 3.10 or newer")
                )
            }
        }
        hasCheckedSearxngInstallation = true
    }

    private func startSearxngAndUpdateChecklist() async {
        checklist.start(StartupStepID.startSearxng)
        await searxngService.start()
        switch searxngService.status {
        case .running:
            checklist.succeed(StartupStepID.startSearxng)
        case .failed(let message):
            checklist.fail(StartupStepID.startSearxng, message: message)
        case .notInstalled, .installing, .starting:
            checklist.fail(StartupStepID.startSearxng, message: appString("Didn't finish starting"))
        }
    }

    /// `true` from the moment startup finds search not installed until it is
    /// installed or the user says "Not now" — drives the splash's
    /// "Set up web search" prompt with its Install button.
    private(set) var isSearchInstallOffered = false
    var searchInstallStatus: SearxngServiceStatus { searxngService.status }
    var searchInstallConsoleLines: [String] { searxngService.consoleLines }
    var searchSetupStages: [SearxngSetupStage] { searxngService.activeStages }
    var searchSetupStageStatuses: [SearxngSetupStage: SearxngStageStatus] { searxngService.stageStatuses }
    /// `true` while the engine is installing or starting, i.e. stage circles should show.
    var isSearchSetupInProgress: Bool {
        switch searxngService.status {
        case .installing, .starting: return true
        case .notInstalled, .running, .failed: return false
        }
    }

    /// Records real download progress for a checklist row, scaled into
    /// `lower...upper` when the row covers several downloads in turn.
    private func setProgress(_ fraction: Double, step stepID: String, from lower: Double = 0, to upper: Double = 1) {
        let scaled = lower + (upper - lower) * min(max(fraction, 0), 1)
        stepProgress[stepID] = scaled
        currentDownloadFraction = scaled
    }

    private func clearProgress(step stepID: String) {
        stepProgress[stepID] = nil
        currentDownloadFraction = stepProgress.values.max()
    }

    /// Passes an install's console lines and real progress on to the UI.
    private func installReporter(step stepID: String, from lower: Double = 0, to upper: Double = 1) -> @Sendable (OllamaInstallEvent) -> Void {
        { [weak self] event in
            Task { @MainActor [weak self] in
                switch event {
                case .message(let line): self?.consoleLines.append(line)
                case .progress(let fraction): self?.setProgress(fraction, step: stepID, from: lower, to: upper)
                }
            }
        }
    }

    /// Runs a pull, appending its output and following its real progress.
    private func streamPull(_ command: AllowlistedCommand, step stepID: String, from lower: Double = 0, to upper: Double = 1) async throws {
        for await line in try commandRunner.run(command) {
            try Task.checkCancellation()
            consoleLines.append(line.text)
            if let fraction = line.fraction { setProgress(fraction, step: stepID, from: lower, to: upper) }
        }
    }

    /// Progress (0...1) for a checklist row that belongs to the search
    /// engine while it installs or starts; `nil` for every other row, which
    /// keeps its normal spinner.
    func runningProgress(forStep stepID: String) -> Double? {
        if let downloadProgress = stepProgress[stepID] { return downloadProgress }
        guard isSearchSetupInProgress, stepID == StartupStepID.checkSearxngInstalled || stepID == StartupStepID.startSearxng else { return nil }
        return searxngService.overallProgress()
    }

    /// The prompt's Install button.
    func installSearchEngine() {
        runningTask = Task { [weak self] in await self?.performInstallSearxng() }
    }

    /// The prompt's "Not now": hides the prompt and skips search for this session.
    func declineSearchInstall() {
        isSearchInstallOffered = false
        checklist.cancel(StartupStepID.checkSearxngInstalled)
    }

    /// `true` while search can't install because no Python 3.10+ exists —
    /// the splash and Settings then show the Homebrew / "how to get Python" help.
    var searchNeedsPython: Bool { searxngService.pythonSetupNeeded }
    var isHomebrewAvailableForSearch: Bool { searxngService.isHomebrewAvailable }

    /// The "Install Python with Homebrew" button.
    func installSearchPythonWithHomebrew() {
        runningTask = Task { [weak self] in await self?.performInstallSearxng(installingPythonWithHomebrew: true) }
    }

    private func performInstallSearxng(installingPythonWithHomebrew: Bool = false) async {
        checklist.start(StartupStepID.checkSearxngInstalled)
        if installingPythonWithHomebrew {
            await searxngService.installPythonWithHomebrewThenInstall()
        } else {
            await searxngService.install()
        }
        switch searxngService.status {
        case .running:
            isSearchInstallOffered = false
            checklist.succeed(StartupStepID.checkSearxngInstalled)
            checklist.succeed(StartupStepID.startSearxng)
        case .failed(let message):
            checklist.fail(StartupStepID.checkSearxngInstalled, message: message)
        case .notInstalled, .installing, .starting:
            checklist.fail(StartupStepID.checkSearxngInstalled, message: appString("Didn't finish installing"))
        }
    }

    /// Settings' "Run checks again" button: resets and re-runs every
    /// blocking and non-blocking check, including the dynamically-appended
    /// rows that `reset()` alone would leave stuck at `.pending`.
    func rerunAllChecks() async {
        await retry()
        await fetchKanjiGradeDataIfNeeded()
        await fetchDictionaryDataIfNeeded()
        await checkSympyAvailabilityIfNeeded()
        await checkMathStepsAvailabilityIfNeeded()
        await checkForOllamaUpdatesIfNeeded()
        await maintainUserPreferenceMemoryIfNeeded()
        await checkSearxngIfNeeded()
    }

    /// Creates the app's Python venv (`PythonMathPaths`) when it doesn't
    /// exist yet. A no-op once it does.
    private func createPythonEnvironmentIfNeeded() async throws {
        guard !pythonEnvironmentCommandRunner.hasVirtualEnvironment else { return }
        for await line in try pythonEnvironmentCommandRunner.run(.createVirtualEnvironment) {
            try Task.checkCancellation()
            consoleLines.append(line.text)
        }
    }

    private func performInstallSympy() async {
        isSympyInstallInProgress = true
        consoleLines = []
        checklist.appendStep(id: StartupStepID.installSympy, title: appString("Install sympy"))
        checklist.start(StartupStepID.installSympy)
        do {
            // Packages only ever go into the app's own venv, so create it first.
            try await createPythonEnvironmentIfNeeded()
            for await line in try pythonEnvironmentCommandRunner.run(.installSympy) {
                try Task.checkCancellation()
                consoleLines.append(line.text)
            }
            try Task.checkCancellation()
            checklist.succeed(StartupStepID.installSympy)
            isSympyInstallOffered = false
        } catch is CancellationError {
            checklist.cancel(StartupStepID.installSympy)
        } catch {
            // Not an install offer: the failed row's Retry is the way back.
            isSympyInstallOffered = false
            checklist.fail(StartupStepID.installSympy, message: "\(error)")
        }
        isSympyInstallInProgress = false
    }

    /// Checks for Ollama/model updates at launch — the same check Settings'
    /// manual "Check for Ollama and model updates" button already runs
    /// (`UpdateChecker`), now also run automatically and non-blockingly on
    /// every launch. Never applies anything itself; that still only
    /// happens through Settings' confirmed `UpdateCheckCoordinator` flow.
    func checkForOllamaUpdatesIfNeeded() async {
        checklist.appendStep(id: StartupStepID.checkForOllamaUpdates, title: appString("Check for updates"))
        // This runs alongside the Ollama checks, so the server may not be up yet. Comparing
        // models needs the server's list of installed models; without it every model looks
        // "not installed" and nothing would ever be reported as outdated. Wait for it first.
        guard await waitForOllamaToAnswer() else {
            checklist.cancel(StartupStepID.checkForOllamaUpdates)
            hasFinishedUpdateCheck = true
            return
        }
        checklist.start(StartupStepID.checkForOllamaUpdates)
        do {
            let result = try await updateChecker.checkForUpdates()
            isOllamaUpgradeAvailable = result.ollamaUpdateAvailable
            outdatedModelNames = result.outdatedModelNames ?? []
            let runtimeUpdates = await runtimeUpdater?.checkForUpdates() ?? []
            // Only system tools (Homebrew's Node and Python) are
            // offered. SymPy and mathsteps live in the app's own venv/folder,
            // so their upgrades are applied quietly.
            runtimeUpdatesAvailable = runtimeUpdates.filter { !Self.isAppLocalRuntimeUpdate($0) }
            await applyAppLocalRuntimeUpdates(runtimeUpdates.filter(Self.isAppLocalRuntimeUpdate))
            checklist.succeed(StartupStepID.checkForOllamaUpdates)
        } catch {
            checklist.fail(StartupStepID.checkForOllamaUpdates, message: "\(error)")
        }
        hasFinishedUpdateCheck = true
    }

    /// Waits until Ollama answers, so the update check sees the installed models.
    /// - Returns `false` when startup ended without a running server (declined, failed or
    ///   cancelled install) or the task was cancelled: the check is skipped.
    /// - While the user is deciding on the install prompt, or Ollama is being installed or
    ///   started, it keeps waiting, since the check is only useful afterwards.
    /// - If startup itself never moves on from `.checking` (no start in progress), it stops
    ///   waiting after `maxPollAttempts` tries and returns `true`, so it can never hang.
    private func waitForOllamaToAnswer() async -> Bool {
        var attemptsWhileChecking = 0
        while !Task.isCancelled {
            if case .reachable = await healthChecker.checkHealth() { return true }
            switch phase {
            case .failed, .cancelled, .declinedInstallOllama:
                return false
            case .checking:
                attemptsWhileChecking += 1
                if attemptsWhileChecking >= maxPollAttempts { return true }
            default:
                break
            }
            try? await Task.sleep(for: pollInterval)
        }
        return false
    }

    /// SymPy (app venv) and mathsteps (app folder) — nothing outside the
    /// app's own Application Support folder changes when these upgrade.
    private static func isAppLocalRuntimeUpdate(_ update: RuntimeComponentUpdate) -> Bool {
        update.id == "pip.sympy" || update.id == "npm.mathsteps"
    }

    /// Best effort: a failed quiet upgrade just leaves the older version in
    /// place and is retried at the next launch.
    private func applyAppLocalRuntimeUpdates(_ updates: [RuntimeComponentUpdate]) async {
        guard let runtimeUpdater else { return }
        for update in updates {
            guard let command = update.upgrade, let stream = try? runtimeUpdater.run(command) else { continue }
            for await line in stream { consoleLines.append(line.text) }
        }
    }

    /// The Upgrade button: upgrades Ollama, the runtime dependencies, and any
    /// installed model whose registry version is newer (compared by digest, so
    /// nothing is offered unless a model really changed).
    func userConfirmedUpgrade() {
        guard isUpgradeOffered, !isUpgradeInProgress else { return }
        runningTask = Task { [weak self] in await self?.performUpgrade() }
    }

    private func performUpgrade() async {
        isUpgradeInProgress = true
        consoleLines = []
        checklist.appendStep(id: StartupStepID.upgradeDependencies, title: appString("Upgrade Ollama, models and runtime tools"))
        checklist.start(StartupStepID.upgradeDependencies)
        defer { clearProgress(step: StartupStepID.upgradeDependencies) }
        do {
            // The row covers the server update and each model in turn; each part
            // fills its own share of the ring with its real progress.
            let partCount = (isOllamaUpgradeAvailable ? 1 : 0) + outdatedModelNames.count
            var partIndex = 0
            func share(_ index: Int) -> (Double, Double) { (Double(index) / Double(max(partCount, 1)), Double(index + 1) / Double(max(partCount, 1))) }
            if isOllamaUpgradeAvailable {
                let (lower, upper) = share(partIndex)
                try await ollamaRuntime.updateToLatest(report: installReporter(step: StartupStepID.upgradeDependencies, from: lower, to: upper))
                partIndex += 1
                isOllamaUpgradeAvailable = false
            }
            if let runtimeUpdater {
                for update in runtimeUpdatesAvailable {
                    guard let command = update.upgrade else { continue }
                    for await line in try runtimeUpdater.run(command) {
                        try Task.checkCancellation()
                        consoleLines.append(line.text)
                    }
                    // The search engine keeps running the old version until it is restarted.
                    if case .searxngUpgrade = command { await searxngService.restart() }
                }
                // Informational entries stay listed; everything upgradable is done.
                runtimeUpdatesAvailable = runtimeUpdatesAvailable.filter { $0.upgrade == nil }
            }
            // Model updates: `ollama pull` only downloads the layers that changed.
            for modelName in outdatedModelNames {
                let (lower, upper) = share(partIndex)
                try await streamPull(.pullModel(name: modelName), step: StartupStepID.upgradeDependencies, from: lower, to: upper)
                partIndex += 1
            }
            outdatedModelNames = []
            try Task.checkCancellation()
            checklist.succeed(StartupStepID.upgradeDependencies)
        } catch is CancellationError {
            checklist.cancel(StartupStepID.upgradeDependencies)
        } catch {
            checklist.fail(StartupStepID.upgradeDependencies, message: "\(error)")
        }
        isUpgradeInProgress = false
    }

    /// Reviews everything learned about the user so far and asks a model
    /// to merge near-duplicates, resolve contradictions, and drop
    /// anything no longer useful — `UserPreferenceMemoryMaintainer`
    /// itself throttles this to once a day and skips it below a minimum
    /// entry count, so most launches resolve this step instantly. Same
    /// "not required to pass startup" shape as
    /// `fetchKanjiGradeDataIfNeeded()`: never touches `phase`, and never
    /// throws.
    func maintainUserPreferenceMemoryIfNeeded() async {
        checklist.appendStep(id: StartupStepID.maintainUserPreferenceMemory, title: appString("Review learned preferences"))
        checklist.start(StartupStepID.maintainUserPreferenceMemory)
        await userPreferenceMemoryMaintainer.maintainIfNeeded()
        checklist.succeed(StartupStepID.maintainUserPreferenceMemory)
    }

    /// Resets the checklist and console, then runs the read-only checks again.
    func retry() async {
        checklist.reset()
        consoleLines = []
        await start()
    }

    /// Re-runs whichever non-blocking check produced a failed row (only
    /// `fetchKanjiGradeData` and `checkForOllamaUpdates` ever fail; `start()`'s
    /// own blocking steps are only ever retried via `retry()`), right from
    /// that row's own Retry button. No-op for any other id.
    func retryFailedStep(_ stepID: String) {
        switch stepID {
        case StartupStepID.fetchKanjiGradeData:
            runningTask = Task { [weak self] in await self?.fetchKanjiGradeDataIfNeeded() }
        case StartupStepID.checkForOllamaUpdates:
            runningTask = Task { [weak self] in await self?.checkForOllamaUpdatesIfNeeded() }
        case StartupStepID.checkModelCoverage:
            runningTask = Task { [weak self] in await self?.pullRecommendedCoverageModels() }
        case StartupStepID.checkSearxngInstalled:
            runningTask = Task { [weak self] in await self?.performInstallSearxng() }
        case StartupStepID.startSearxng:
            runningTask = Task { [weak self] in await self?.startSearxngAndUpdateChecklist() }
        case StartupStepID.installSympy:
            runningTask = Task { [weak self] in await self?.performInstallSympy() }
        case StartupStepID.installMathSteps:
            runningTask = Task { [weak self] in await self?.performInstallMathSteps() }
        default:
            break
        }
    }

    /// Dismisses a failed non-blocking check's row without fixing it, so the
    /// splash screen can resume auto-advancing — neither check is ever
    /// required to pass startup, so a user who doesn't want to retry
    /// shouldn't be stuck looking at it.
    func dismissFailedStep(_ stepID: String) {
        if stepID == StartupStepID.checkSearxngInstalled { isSearchInstallOffered = false }
        checklist.cancel(stepID)
    }

    private func performInstallOllama() async {
        phase = .installingOllama
        consoleLines = []
        checklist.start(StartupStepID.checkOllamaInstalled)
        defer { clearProgress(step: StartupStepID.checkOllamaInstalled) }
        do {
            try await ollamaRuntime.install(report: installReporter(step: StartupStepID.checkOllamaInstalled))
            try Task.checkCancellation()
        } catch is CancellationError {
            checklist.cancel(StartupStepID.checkOllamaInstalled)
            phase = .cancelled
            return
        } catch {
            checklist.fail(StartupStepID.checkOllamaInstalled, message: "\(error)")
            phase = .failed(message: appString("Couldn't install Ollama: \(String(describing: error))"))
            return
        }
        guard ollamaRuntime.isInstalled else {
            let message = appString("Install finished but Ollama still isn't found")
            checklist.fail(StartupStepID.checkOllamaInstalled, message: message)
            phase = .failed(message: message)
            return
        }
        checklist.succeed(StartupStepID.checkOllamaInstalled)
        await checkOllamaRunningThenModels()
    }

    private func performStartOllama() async {
        phase = .startingOllama
        consoleLines = []
        checklist.start(StartupStepID.checkOllamaRunning)
        do {
            // Returns once the server answers, so the poll below confirms the model list.
            try await ollamaRuntime.start()
            try Task.checkCancellation()
        } catch is CancellationError {
            checklist.cancel(StartupStepID.checkOllamaRunning)
            phase = .cancelled
            return
        } catch {
            checklist.fail(StartupStepID.checkOllamaRunning, message: error.localizedDescription)
            phase = .failed(message: appString("Couldn't start Ollama: \(error.localizedDescription)"))
            return
        }

        for attempt in 0..<maxPollAttempts {
            if Task.isCancelled {
                checklist.cancel(StartupStepID.checkOllamaRunning)
                phase = .cancelled
                return
            }
            if case .reachable(let installedModelNames) = await healthChecker.checkHealth() {
                checklist.succeed(StartupStepID.checkOllamaRunning)
                await checkRequiredModels(installedModelNames: installedModelNames)
                return
            }
            if attempt < maxPollAttempts - 1 {
                try? await Task.sleep(for: pollInterval)
            }
        }
        let message = appString("Ollama still isn't responding after starting it")
        checklist.fail(StartupStepID.checkOllamaRunning, message: message)
        phase = .failed(message: message)
    }

    private func performPullMissingModels() async {
        guard case .promptPullMissingModels(let missing) = phase else { return }
        phase = .pullingModels
        consoleLines = []
        var installedAfterPull = installedModelNamesAtLastCheck
        for modelName in missing {
            guard hasSufficientDiskSpace() else {
                let stepID = StartupStepID.pullModel(modelName)
                checklist.appendStep(id: stepID, title: appString("Pull \(modelName)"))
                checklist.fail(stepID, message: appString("Not enough free disk space"))
                phase = .failed(message: appString("Not enough free disk space to download \(modelName). Free up space and try again."))
                return
            }
            let stepID = StartupStepID.pullModel(modelName)
            checklist.appendStep(id: stepID, title: appString("Pull \(modelName)"))
            checklist.start(stepID)
            defer { clearProgress(step: stepID) }
            do {
                try await streamPull(.pullModel(name: modelName), step: stepID)
                try Task.checkCancellation()
                checklist.succeed(stepID)
                installedAfterPull.append(modelName)
            } catch is CancellationError {
                checklist.cancel(stepID)
                phase = .cancelled
                return
            } catch {
                checklist.fail(stepID, message: "\(error)")
                phase = .failed(message: appString("Couldn't pull \(modelName): \(String(describing: error))"))
                return
            }
        }
        checklist.succeed(StartupStepID.checkRequiredModels)
        evaluateModelCoverage(installedModelNames: installedAfterPull)
        phase = .ready
    }

    private func performPullOptionalModel(_ modelName: String) async {
        guard hasSufficientDiskSpace() else {
            optionalModelPullInProgress = nil
            phase = .failed(message: appString("Not enough free disk space to download \(modelName). Free up space and try again."))
            return
        }
        optionalModelPullInProgress = modelName
        consoleLines = []
        let stepID = StartupStepID.pullModel(modelName)
        checklist.appendStep(id: stepID, title: appString("Pull \(modelName)"))
        checklist.start(stepID)
        defer { clearProgress(step: stepID) }
        do {
            try await streamPull(.pullModel(name: modelName), step: stepID)
            try Task.checkCancellation()
            checklist.succeed(stepID)
            optionalModelNamesAvailable.removeAll { $0 == modelName }
        } catch is CancellationError {
            checklist.cancel(stepID)
        } catch {
            checklist.fail(stepID, message: "\(error)")
        }
        optionalModelPullInProgress = nil
    }

    private func checkOllamaRunningThenModels() async {
        checklist.start(StartupStepID.checkOllamaRunning)
        await pace()
        switch await healthChecker.checkHealth() {
        case .unreachable:
            checklist.fail(StartupStepID.checkOllamaRunning, message: appString("Ollama isn't running"))
            if ollamaRuntime.managesServerProcess {
                // The app's own private server: starting it needs no prompt.
                await performStartOllama()
            } else {
                // An external server is the user's to run; say where we looked.
                phase = .failed(message: appString("Couldn't reach Ollama at \(OllamaServerSettingsStore().baseURL.absoluteString). Start it, or switch to the built-in server in Settings, then retry."))
            }
        case .reachable(let installedModelNames):
            checklist.succeed(StartupStepID.checkOllamaRunning)
            await checkRequiredModels(installedModelNames: installedModelNames)
        }
    }

    /// The installed list from the most recent health check, kept so the
    /// coverage check can include models pulled afterward.
    private var installedModelNamesAtLastCheck: [String] = []

    /// Raises the "Check model coverage" alert when no installed model fills
    /// one of code / vision / general / thinking; clears it once covered.
    private func evaluateModelCoverage(installedModelNames: [String]) {
        let connectorServices = enabledConnectorServices()
        missingModelCategories = ModelCoverage.missingCategories(installedModelNames: installedModelNames, catalog: modelCatalog, connectorServices: connectorServices)
        categoriesCoveredByCloud = ModelCoverage.categoriesCoveredByConnectors(installedModelNames: installedModelNames, catalog: modelCatalog, connectorServices: connectorServices)
        recommendedCoverageModelNames = ModelCoverage.recommendedModelNames(
            for: missingModelCategories,
            installedModelNames: installedModelNames,
            manifest: manifest,
            catalog: modelCatalog
        )
        // Local models are preferred; say plainly when cloud is what covers a category.
        var coverageTitle = appString("Check model coverage")
        if !categoriesCoveredByCloud.isEmpty {
            let covered = categoriesCoveredByCloud.map { "\($0.category.displayName): \($0.service.shortName)" }.joined(separator: ", ")
            coverageTitle += appString(" — covered by cloud (\(covered))")
        }
        checklist.appendStep(id: StartupStepID.checkModelCoverage, title: coverageTitle)
        if missingModelCategories.isEmpty {
            checklist.succeed(StartupStepID.checkModelCoverage)

        } else {
            let names = missingModelCategories.map(\.displayName).joined(separator: ", ")
            checklist.fail(StartupStepID.checkModelCoverage, message: appString("No \(names) model installed"))
        }
    }

    private func pullRecommendedCoverageModels() async {
        isInstallingCoverageModels = true
        for modelName in recommendedCoverageModelNames {
            await performPullOptionalModel(modelName)
        }
        // Re-read what Ollama actually has, so a pull that failed doesn't
        // count as covered.
        if case .reachable(let installedNames) = await healthChecker.checkHealth() {
            installedModelNamesAtLastCheck = installedNames
        }
        evaluateModelCoverage(installedModelNames: installedModelNamesAtLastCheck)
        isInstallingCoverageModels = false
    }

    /// The prompt's Install button: pulls every recommended model.
    func installRecommendedCoverageModels() {
        guard !isInstallingCoverageModels, !recommendedCoverageModelNames.isEmpty else { return }
        runningTask = Task { [weak self] in await self?.pullRecommendedCoverageModels() }
    }

    /// The prompt's "Other" field: pulls a hand-typed model and records it as
    /// filling `category`, so it counts toward coverage even though it isn't
    /// in the bundled catalog. Invalid names are rejected before any process
    /// starts; `lastCustomInstallError` explains why.
    func installCustomCoverageModel(named rawName: String, filling category: ModelCategory) {
        let name = modelNameToInstall(typed: rawName, filling: category)
        guard !isInstallingCoverageModels else { return }
        guard AllowlistedCommandRunner.isValidUserChosenModelName(name) else {
            lastCustomInstallError = appString("That doesn't look like an Ollama model name (for example llama3.2-vision:11b).")
            return
        }
        lastCustomInstallError = nil
        runningTask = Task { [weak self] in await self?.pullCustomCoverageModel(name, filling: category) }
    }

    private(set) var lastCustomInstallError: String?

    /// The bundled model suggested for `category` (the first manifest model
    /// with that strength that isn't installed), shown greyed out in the
    /// "Other" field and installed when the field is left empty.
    func suggestedModelName(for category: ModelCategory) -> String? {
        ModelCoverage.recommendedModelNames(for: [category], installedModelNames: installedModelNamesAtLastCheck, manifest: manifest, catalog: modelCatalog).first
    }

    /// What to pull: whatever was typed, or — when the field is blank — the
    /// suggestion for the category.
    func modelNameToInstall(typed rawName: String, filling category: ModelCategory) -> String {
        let typed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        return typed.isEmpty ? (suggestedModelName(for: category) ?? "") : typed
    }

    private func pullCustomCoverageModel(_ name: String, filling category: ModelCategory) async {
        isInstallingCoverageModels = true
        consoleLines = []
        do {
            defer { clearProgress(step: "pullCustomModel") }
            try await streamPull(.pullUserChosenModel(name: name), step: "pullCustomModel")
        } catch {
            lastCustomInstallError = appString("Couldn't install \(name): \(String(describing: error))")
            isInstallingCoverageModels = false
            return
        }
        if case .reachable(let installedNames) = await healthChecker.checkHealth() {
            installedModelNamesAtLastCheck = installedNames
            if installedNames.contains(name) {
                UserModelCategoryStore().assign(modelName: name, strength: category.strength)
                modelCatalog = modelCatalog.merged(with: [name: [category.strength]])
            } else {
                lastCustomInstallError = appString("\(name) didn't install — check the name and try again.")
            }
        }
        evaluateModelCoverage(installedModelNames: installedModelNamesAtLastCheck)
        isInstallingCoverageModels = false
    }

    /// The prompt's "Not now": hides the prompt for this launch; the failed
    /// checklist row stays available to retry from.
    func declineCoveragePrompt() {
        hasDeclinedCoveragePrompt = true
        checklist.cancel(StartupStepID.checkModelCoverage)
    }

    private func checkRequiredModels(installedModelNames: [String]) async {
        installedModelNamesAtLastCheck = installedModelNames
        checklist.start(StartupStepID.checkRequiredModels)
        await pace()
        // Computed regardless of branch: even when required models are
        // missing now, `performPullMissingModels` only pulls those and
        // reaches `.ready` directly, so the optional-model offer needs to be
        // captured here, before any pulling happens.
        let installed = Set(installedModelNames)
        optionalModelNamesAvailable = manifest.optionalModelNames.filter { !installed.contains($0) }

        let missing = manifest.missingRequiredModels(installedModelNames: installedModelNames)
        if missing.isEmpty {
            checklist.succeed(StartupStepID.checkRequiredModels)
            evaluateModelCoverage(installedModelNames: installedModelNames)
            phase = .ready
        } else {
            checklist.fail(StartupStepID.checkRequiredModels, message: appString("Missing: \(missing.joined(separator: ", "))"))
            phase = .promptPullMissingModels(missing)
        }
    }
}
