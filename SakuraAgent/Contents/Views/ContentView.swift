import SwiftUI
import DeclaredAgeRange

/// Root view: shows `SplashScreenView` while Phase 1's startup checks run,
/// then bootstraps the real ManifoldKit chat runtime and hosts
/// `MainChatWindowView` (plan, Phase 8: "one cohesive app window").
struct ContentView: View {
    @State private var isReady = false
    @State private var titleFadeViewModel = BilingualTitleFadeViewModel()
    @State private var chatRuntimeCoordinator: ChatRuntimeCoordinator?
    @State private var startupError: Error?
    @State private var declaredAgeRangeProvider = DeclaredAgeRangeProvider()
    @Environment(\.requestAgeRange) private var requestAgeRange

    private let coordinator: StartupCoordinator
    private let languageController: LanguagePreferenceController
    private let planProgressController = WebsitePlanProgressController()
    private let floatingChecklistController = FloatingChecklistPanelController()
    private let connectionMonitor: OllamaConnectionMonitor
    private let updateCheckCoordinator: UpdateCheckCoordinator
    private let webSearchSettings = WebSearchSettingsStore()
    private let kanjiGradeLevelStore = KanjiGradeLevelStore()
    let voiceInputCoordinator: VoiceInputCoordinator
    let richContentViewerController: RichContentViewerController
    let equationInputCoordinator: EquationInputCoordinator
    let visualSearchStore: VisualSearchStore
    let homeworkScanCoordinator: HomeworkScanCoordinator
    let searxngService: SearxngServiceController

    init(
        voiceInputCoordinator: VoiceInputCoordinator,
        richContentViewerController: RichContentViewerController,
        equationInputCoordinator: EquationInputCoordinator,
        visualSearchStore: VisualSearchStore,
        homeworkScanCoordinator: HomeworkScanCoordinator,
        searxngService: SearxngServiceController
    ) {
        self.voiceInputCoordinator = voiceInputCoordinator
        self.richContentViewerController = richContentViewerController
        self.equationInputCoordinator = equationInputCoordinator
        self.visualSearchStore = visualSearchStore
        self.homeworkScanCoordinator = homeworkScanCoordinator
        self.searxngService = searxngService
        let manifest = (try? RequiredModelManifestLoader.load()) ?? RequiredModelManifest(models: [])
        let processRunner = FoundationProcessRunner()
        let commandRunner = AllowlistedCommandRunner(processRunner: processRunner, manifest: manifest)
        let homebrewLauncher = HomebrewServiceLauncher(commandRunner: commandRunner)
        let runtimeUpdater = RuntimeDependencyUpdater()
        // Compares installed models with the registry by digest, so only changed models are offered.
        let updateChecker = UpdateChecker(commandRunner: commandRunner, manifest: manifest, modelVersionChecker: ModelVersionChecker())
        coordinator = StartupCoordinator(
            healthChecker: OllamaServiceHealthChecker(),
            homebrewLauncher: homebrewLauncher,
            commandRunner: commandRunner,
            manifest: manifest,
            searxngService: searxngService,
            runtimeUpdater: runtimeUpdater,
            updateChecker: updateChecker
        )
        languageController = LanguagePreferenceController()
        connectionMonitor = OllamaConnectionMonitor(homebrewLauncher: homebrewLauncher)
        updateCheckCoordinator = UpdateCheckCoordinator(
            updateChecker: updateChecker,
            commandRunner: commandRunner,
            manifest: manifest,
            runtimeUpdater: runtimeUpdater
        )
    }

    var body: some View {
        if isReady {
            if let chatRuntimeCoordinator {
                MainChatWindowView(
                    coordinator: chatRuntimeCoordinator,
                    languageController: languageController,
                    planProgressController: planProgressController,
                    floatingChecklistController: floatingChecklistController,
                    connectionMonitor: connectionMonitor,
                    updateCheckCoordinator: updateCheckCoordinator,
                    webSearchSettings: webSearchSettings,
                    kanjiGradeLevelStore: kanjiGradeLevelStore,
                    voiceInputCoordinator: voiceInputCoordinator,
                    richContentViewerController: richContentViewerController,
                    equationInputCoordinator: equationInputCoordinator,
                    declaredAgeRangeProvider: declaredAgeRangeProvider,
                    visualSearchStore: visualSearchStore,
                    homeworkScanCoordinator: homeworkScanCoordinator,
                    startupCoordinator: coordinator,
                    searxngService: searxngService
                )
            } else if let startupError {
                VStack(spacing: 8) {
                    Text("Couldn't start the chat.")
                    Text(startupError.localizedDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding()
            } else {
                BilingualTitleFadeView(
                    viewModel: titleFadeViewModel,
                    resolvedLanguage: languageController.preference.resolvedLanguage
                )
                .padding()
                .task {
                    await startChatRuntime()
                }
                .task {
                    // Non-blocking: the system's own permission sheet for
                    // this can take its time, and chat is fully usable
                    // without an age range (the safety checker just
                    // judges conservatively when it's nil).
                    await declaredAgeRangeProvider.requestIfNeeded(using: requestAgeRange)
                }
            }
        } else {
            SplashScreenView(coordinator: coordinator, languageController: languageController) {
                isReady = true
            }
        }
    }

    /// Restores whichever top-level mode-picker selection ("Auto" or a
    /// concrete mode) was last used; a concrete mode also becomes the
    /// starting mode itself (Auto has no mode of its own until the first
    /// draft is classified, so it starts on General Helper until then).
    private func startChatRuntime() async {
        let lastSelection = LastSelectedModeStore().lastSelection
        let initialMode: AssistantMode
        let initialIsAutoModeEnabled: Bool
        switch lastSelection {
        case .specific(let mode):
            initialMode = mode
            initialIsAutoModeEnabled = false
        case .auto:
            initialMode = .generalHelper
            initialIsAutoModeEnabled = true
        case nil:
            initialMode = .generalHelper
            initialIsAutoModeEnabled = false
        }
        do {
            chatRuntimeCoordinator = try await ChatRuntimeCoordinator.start(
                initialMode: initialMode,
                initialIsAutoModeEnabled: initialIsAutoModeEnabled,
                languageController: languageController,
                richContentViewerController: richContentViewerController,
                visualSearchStore: visualSearchStore,
                webSearchSettings: webSearchSettings,
                searxngService: searxngService,
                kanjiGradeLevelStore: kanjiGradeLevelStore
            )
        } catch {
            startupError = error
        }
    }
}
